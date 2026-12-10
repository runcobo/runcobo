require "yaml"
require "./dbmate"

module Runcobo::Tasks
  # Writes the shell scripts in deploy/ that build, upload and run the application on a
  # server, either as binaries under systemd or as docker containers, behind nginx.
  # The scripts belong to the project afterwards: edit them as needed.
  class DeployScripts
    MODES = %w(binary docker)

    TEMPLATES = {
      "config.sh"      => {{ read_file("#{__DIR__}/templates/deploy/config.sh") }},
      "setup.sh"       => {{ read_file("#{__DIR__}/templates/deploy/setup.sh") }},
      "deploy.sh"      => {{ read_file("#{__DIR__}/templates/deploy/deploy.sh") }},
      "rollback.sh"    => {{ read_file("#{__DIR__}/templates/deploy/rollback.sh") }},
      "server.sh"      => {{ read_file("#{__DIR__}/templates/deploy/server.sh") }},
      "nginx.conf"     => {{ read_file("#{__DIR__}/templates/deploy/nginx.conf") }},
      "web.service"    => {{ read_file("#{__DIR__}/templates/deploy/web.service") }},
      "worker.service" => {{ read_file("#{__DIR__}/templates/deploy/worker.service") }},
      "Dockerfile"     => {{ read_file("#{__DIR__}/templates/deploy/Dockerfile") }},
    }

    getter name : String

    def initialize(@root : Path, @mode : String = "binary", @output : IO = STDOUT)
      raise ArgumentError.new("Deploy mode must be one of: #{MODES.join(", ")}") unless MODES.includes?(@mode)
      shard = @root / "shard.yml"
      raise ArgumentError.new("Run cobo add deploy in a project directory (shard.yml not found)") unless File.file?(shard)
      @name = YAML.parse(File.read(shard))["name"]?.try(&.as_s?) || raise ArgumentError.new("shard.yml has no name")
      raise ArgumentError.new("Project name must be lowercase letters, digits, - and _: #{@name}") unless /\A[a-z][a-z0-9_-]*\z/.matches?(@name)
    end

    # Every file this command writes, with its content.
    def files : Hash(String, String)
      files = {
        "deploy/config.sh"   => render("config.sh"),
        "deploy/setup.sh"    => render("setup.sh"),
        "deploy/deploy.sh"   => render("deploy.sh"),
        "deploy/rollback.sh" => render("rollback.sh"),
        "deploy/server.sh"   => render("server.sh"),
        "deploy/nginx.conf"  => render("nginx.conf"),
      }
      if @mode == "binary"
        files["deploy/#{@name}@.service"] = render("web.service")
        files["deploy/#{@name}-worker@.service"] = render("worker.service")
      else
        files["deploy/Dockerfile"] = render("Dockerfile")
      end
      files
    end

    # Writes the files that don't exist yet, so running it again (for example with
    # --docker after switching modes) adds what's missing without touching edits.
    def run
      files.each do |path, content|
        target = @root / path
        if File.exists?(target)
          @output.puts "  skip    #{path} (exists)"
          next
        end
        Dir.mkdir_p(target.parent)
        File.write(target, content)
        File.chmod(target, 0o755) if path.ends_with?(".sh")
        @output.puts "  create  #{path}"
      end
      @output.puts
      @output.puts next_steps
    end

    private def render(template : String) : String
      version, amd64, arm64 = dbmate_release
      TEMPLATES[template]
        .gsub("{{app}}", @name)
        .gsub("{{mode}}", @mode)
        .gsub("{{dbmate_version}}", version)
        .gsub("{{dbmate_amd64}}", amd64)
        .gsub("{{dbmate_arm64}}", arm64)
    end

    # The same pinned dbmate release that cobo installs for local database commands.
    private def dbmate_release : {String, String, String}
      installer = Dbmate::INSTALLER
      version = installer[/^version=(\S+)/m, 1]
      amd64 = installer[/Linux\/x86_64\)\s+asset=linux-amd64\s+digest=([0-9a-f]+)/m, 1]
      arm64 = installer[/Linux\/aarch64\|Linux\/arm64\)\s+asset=linux-arm64\s+digest=([0-9a-f]+)/m, 1]
      {version, amd64, arm64}
    end

    private def next_steps : String
      <<-TEXT
        Next steps:
          1. Set SERVER (and anything else) in deploy/config.sh; set your domain in deploy/nginx.conf
          2. deploy/setup.sh       prepare the server once (asks for sudo there)
          3. Fill in #{"/opt/#{@name}"}/shared/production.env on the server
          4. deploy/deploy.sh      build, upload, migrate and restart
             deploy/rollback.sh    go back to the previous release
        TEXT
    end
  end
end
