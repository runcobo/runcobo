require "digest/sha256"
require "./config"
require "./watcher"
require "../openapi/config"

module Runcobo::Tasks
  # Builds src/main.cr, runs it, and rebuilds and restarts it when its sources change.
  # A new binary replaces the running server only after it builds, so a broken edit
  # leaves the previous version serving. On start it reuses the previous binary when
  # nothing it was built from has changed.
  class DevServer
    ENTRY        = "src/main.cr"
    STOP_TIMEOUT = 10.seconds
    # Directories that are not build inputs, besides hidden ones (.git, .local) and
    # node_modules, which are skipped at any depth: these at the project's root,
    # where lib/ holds the shards, each read from its own root.
    SKIPPED_DIRECTORIES       = %w(lib log tmp)
    SKIPPED_SHARD_DIRECTORIES = %w(docs examples lib log spec tmp)
    # Variables that differ between terminals without changing what crystal build makes.
    VOLATILE_ENVIRONMENT = %w(_ OLDPWD PWD SHLVL TERM_SESSION_ID ITERM_SESSION_ID WINDOWID TMUX_PANE
      SECURITYSESSIONID SSH_AUTH_SOCK SSH_CLIENT SSH_CONNECTION SSH_TTY)

    class Running
      getter process : Process
      getter done = Channel(Nil).new
      property status : Process::Status? = nil

      def initialize(@process : Process)
        spawn do
          @status = @process.wait
          @done.close
        end
      end
    end

    @running : Running? = nil
    @idle = Channel(Nil).new

    def initialize(@settings : Config, @environment : Hash(String, String), @output : IO = STDERR,
                   @interval : Time::Span = 0.5.seconds)
      @directory = @settings.root / ".local/runcobo/dev"
    end

    def binary : Path
      @directory / "server"
    end

    def fingerprint_path : Path
      @directory / "server.fingerprint"
    end

    # A digest of what crystal build reads: the project's and each shard's files
    # outside the skipped directories, following symbolic links, the compiler's
    # settings and the build environment. Files count by path, size and
    # modification time. Nil when a file could not be read, so the caller builds.
    def fingerprint : String?
      digest = Digest::SHA256.new
      digest << ENTRY << "\0"
      digest << Process.run("crystal", ["env"], env: @environment, clear_env: true, chdir: @settings.root) { |process| process.output.gets_to_end }
      @environment.keys.sort!.each do |key|
        digest << key << "=" << @environment[key] << "\0" unless VOLATILE_ENVIRONMENT.includes?(key)
      end
      visited = Set(String).new
      add_files(digest, @settings.root, "", SKIPPED_DIRECTORIES, visited)
      shards = @settings.root / "lib"
      if Dir.exists?(shards)
        Dir.children(shards).sort!.each do |name|
          add_files(digest, shards / name, "lib/#{name}/", SKIPPED_SHARD_DIRECTORIES, visited)
        end
      end
      digest.hexfinal
    rescue File::Error | IO::Error
      nil
    end

    # Follows symbolic links, as crystal build does, reading each directory once.
    private def add_files(digest : Digest, directory : Path, prefix : String, skipped : Array(String), visited : Set(String))
      return unless File.directory?(directory) && visited.add?(File.realpath(directory))
      Dir.children(directory).sort!.each do |name|
        next if name == "node_modules" || skipped.includes?(name)
        path = directory / name
        unless info = File.info?(path)
          digest << prefix << name << "\0missing\0" # A broken link.
          next
        end
        if info.directory?
          add_files(digest, path, "#{prefix}#{name}/", [] of String, visited) unless name.starts_with?('.')
        else
          digest << prefix << name << "\0" << info.size.to_s << "\0" << info.modification_time.to_unix_ns.to_s << "\0"
        end
      end
    end

    def run
      raise ArgumentError.new("cobo dev builds #{ENTRY}, which was not found") unless File.file?(@settings.root / ENTRY)
      Dir.mkdir_p(@directory)
      sources = Watcher.new(@settings.root)
      configs = Watcher.new(@settings.root, Watcher::CONFIGS)
      {Signal::INT, Signal::TERM}.each do |signal|
        signal.trap do
          stop
          exit
        end
      end
      log "Watching src/ and config/locales/ for changes"
      restart(reuse: true)
      loop do
        running = @running
        select
        when (running.try(&.done) || @idle).receive?
          if running && @running.same?(running)
            @running = nil
            log "Server exited (#{running.status.try(&.exit_code)}); waiting for changes"
          end
        when timeout(@interval)
          changed = sources.changes
          unless changed.empty?
            # Let a burst of saves finish before building.
            until (more = sources.changes).empty?
              changed.concat(more)
              sleep @interval
            end
            changed.uniq!
            log "#{changed.first}#{changed.size > 1 ? " and #{changed.size - 1} more" : ""} changed; rebuilding"
            restart
          end
          configs.changes.each { |path| log "#{path} changed; restart cobo dev to apply it" }
        end
      end
    end

    # Builds a new binary and swaps it in only if the build succeeds. With *reuse*,
    # starts the previous binary instead when its fingerprint still matches.
    def restart(reuse : Bool = false) : Bool
      if reuse
        inputs = fingerprint
        if inputs && File.file?(binary) && File.exists?(fingerprint_path) && File.read(fingerprint_path) == inputs
          log "Nothing changed since the last build; reusing it"
          start
          return true
        end
      end
      next_binary = @directory / "server.next"
      started = Time.instant
      build = Process.new("crystal", ["build", ENTRY, "-o", next_binary.to_s],
        env: @environment, clear_env: true, chdir: @settings.root, output: @output, error: @output)
      # A rebuild takes the fingerprint while the compiler runs, so it adds no wait.
      inputs = fingerprint unless reuse
      status = build.wait
      unless status.success?
        File.delete?(next_binary)
        log(@running ? "Build failed; the previous server keeps running" : "Build failed; waiting for changes")
        return false
      end
      log "Built in #{(Time.instant - started).total_seconds.round(1)}s"
      stop
      File.delete?(fingerprint_path)
      File.rename(next_binary, binary)
      File.write(fingerprint_path, inputs) if inputs
      start
      true
    end

    private def start
      @running = Running.new(Process.new(binary.to_s, env: @environment, clear_env: true, chdir: @settings.root,
        input: Process::Redirect::Inherit, output: Process::Redirect::Inherit, error: Process::Redirect::Inherit))
    end

    # Asks the server to shut down gracefully, then kills it after STOP_TIMEOUT.
    def stop
      return unless running = @running
      @running = nil
      signal(running.process, Signal::TERM)
      select
      when running.done.receive?
      when timeout(STOP_TIMEOUT)
        signal(running.process, Signal::KILL)
        running.done.receive?
      end
    end

    private def signal(process : Process, signal : Signal)
      process.signal(signal)
    rescue RuntimeError
      # The process already exited.
    end

    private def log(message : String)
      @output.puts "cobo: #{message}"
    end
  end
end
