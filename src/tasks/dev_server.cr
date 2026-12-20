require "./config"
require "./watcher"
require "../openapi/config"

module Runcobo::Tasks
  # Builds src/main.cr, runs it, and rebuilds and restarts it when its sources change.
  # A new binary replaces the running server only after it builds, so a broken edit
  # leaves the previous version serving.
  class DevServer
    ENTRY        = "src/main.cr"
    STOP_TIMEOUT = 10.seconds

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
      restart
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

    # Builds a new binary and swaps it in only if the build succeeds.
    def restart : Bool
      next_binary = @directory / "server.next"
      started = Time.instant
      # With OpenAPI on, the development build serves Swagger UI at /docs.
      flags = Runcobo::OpenAPI::Config.enabled?(@settings.root) ? ["-Druncobo_dev"] : [] of String
      status = Process.run("crystal", ["build", ENTRY, "-o", next_binary.to_s] + flags,
        env: @environment, clear_env: true, chdir: @settings.root, output: @output, error: @output)
      unless status.success?
        File.delete?(next_binary)
        log(@running ? "Build failed; the previous server keeps running" : "Build failed; waiting for changes")
        return false
      end
      log "Built in #{(Time.instant - started).total_seconds.round(1)}s"
      stop
      File.rename(next_binary, binary)
      @running = Running.new(Process.new(binary.to_s, env: @environment, clear_env: true, chdir: @settings.root,
        input: Process::Redirect::Inherit, output: Process::Redirect::Inherit, error: Process::Redirect::Inherit))
      true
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
