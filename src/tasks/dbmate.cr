require "./support"

module Runcobo::Tasks
  # Resolves dbmate for database commands. The pinned release is downloaded
  # only when a command needs it and no installed copy is available, so
  # installing Runcobo as a library never downloads development tools.
  class Dbmate
    INSTALLER = {{ read_file("#{__DIR__}/../../scripts/install-dbmate.sh") }}

    def initialize(@root : Path, @runner : Runner = Runner.new, @path : String? = ENV["PATH"]?)
    end

    # Project-local copy installed on first use.
    def cached : Path
      @root / ".local/runcobo/dbmate/dbmate"
    end

    # Prefers `runcobo-dbmate` beside `cobo` (from `make install`), then
    # `dbmate` on the search path, then the project-local pinned copy.
    def executable : String
      if (own = Process.executable_path) && (sibling = Process.find_executable(File.join(File.dirname(own), "runcobo-dbmate")))
        return sibling
      end
      if found = Process.find_executable("dbmate", path: @path, pwd: @root)
        return found
      end
      install
      cached.to_s
    end

    # The installer exits early when the cached binary matches the pinned
    # checksum, and the lock keeps concurrent commands from racing.
    def install : Nil
      Dir.mkdir_p(cached.parent)
      File.open(cached.parent / "install.lock", "a", perm: 0o600) do |lock|
        lock.flock_exclusive
        Runcobo::Tasks.temporary_directory("cobo-dbmate-") do |directory|
          script = directory / "install-dbmate.sh"
          File.write(script, INSTALLER)
          @runner.run("sh", [script.to_s, cached.to_s])
        end
      end
    end
  end
end
