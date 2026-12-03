require "spec"
require "../../src/tasks"

module TaskSpec
  ROOT = Path[__DIR__].parent.parent
  # A PostgreSQL project without other files, for specs that only need settings.
  PROJECT = ROOT / "spec/tasks/fixtures/project"
  alias Call = NamedTuple(command: String, args: Array(String), env: Hash(String, String)?, chdir: Path?, input: Process::Stdio, capture: Bool, quiet: Bool, check: Bool)

  class FakeRunner < Runcobo::Tasks::Runner
    getter calls = [] of Call
    property handler : Proc(Call, Runcobo::Tasks::Result) = ->(call : Call) { Runcobo::Tasks::Result.new(0) }

    def run(command : String, args : Array(String) = [] of String, *, env : Hash(String, String)? = nil, chdir : Path? = nil, input : Process::Stdio = Process::Redirect::Close, capture : Bool = false, quiet : Bool = false, check : Bool = true) : Runcobo::Tasks::Result
      call = {command: command, args: args, env: env, chdir: chdir, input: input, capture: capture, quiet: quiet, check: check}
      calls << call
      result = handler.call(call)
      raise Runcobo::Tasks::CommandError.new(command, result.exit_code, result.error) if check && result.exit_code != 0
      result
    end
  end

  def self.settings(root : Path) : Runcobo::Tasks::Config
    FileUtils.cp(PROJECT / "sqlc.yaml", root / "sqlc.yaml") unless File.exists?(root / "sqlc.yaml")
    Runcobo::Tasks::Config.new(root, "sample", "sample", "tester", 55439, secret_environment: "JWT_SECRET", seed_command: ["crystal", "run", "src/seed_main.cr"], development_environment: {"HOST" => "127.0.0.1", "PORT" => "3108"}, public_base_environment: "PUBLIC_BASE_URL")
  end

  def self.migration(root : Path, version = "20261120082720", name = "sample") : Path
    Dir.mkdir_p(root / "db/migrations")
    path = root / "db/migrations/#{version}_create_#{name}.sql"
    File.write(path, "-- migrate:up\nCREATE TABLE #{name} (id bigint);\n\n-- migrate:down\nDROP TABLE #{name};\n")
    path
  end

  # Puts an executable `dbmate` first on PATH for the block and returns its path.
  def self.with_dbmate_on_path(root : Path, &) : String
    directory = root / "fake-bin"
    Dir.mkdir_p(directory)
    executable = directory / "dbmate"
    File.write(executable, "#!/bin/sh\nexit 0\n")
    File.chmod(executable, 0o755)
    previous = ENV["PATH"]?
    ENV["PATH"] = [directory.to_s, previous].compact.join(':')
    begin
      yield
    ensure
      previous ? (ENV["PATH"] = previous) : ENV.delete("PATH")
    end
    executable.to_s
  end

  def self.snapshot(root : Path)
    Dir.glob((root / "**/*").to_s).select { |path| File.file?(path) }.to_h do |file|
      path = Path[file]
      {path.relative_to(root).to_s, {Digest::SHA256.hexdigest(File.read(path)), File.info(path).modification_time, File.info(path).permissions}}
    end
  end
end
