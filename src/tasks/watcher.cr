module Runcobo::Tasks
  # Detects changed files by comparing modification times between scans. Polling
  # needs only the standard library and works the same on every platform.
  class Watcher
    SOURCES = %w(src/**/*.cr src/**/*.jbuilder src/**/*.water src/**/*.ecr config/locales/**/*.yml shard.lock)
    CONFIGS = %w(runcobo.yml sqlc.yaml)

    @state : Hash(String, Time)

    def initialize(@root : Path, @patterns : Array(String) = SOURCES)
      @state = scan
    end

    def scan : Hash(String, Time)
      files = {} of String => Time
      @patterns.each do |pattern|
        Dir.glob((@root / pattern).to_s).each do |path|
          info = File.info?(path)
          files[path] = info.modification_time if info && info.file?
        end
      end
      files
    end

    # Files added, modified or removed since the previous call, relative to the root.
    def changes : Array(String)
      current = scan
      changed = (current.keys | @state.keys).select { |path| current[path]? != @state[path]? }
      @state = current
      changed.map { |path| Path[path].relative_to(@root).to_s }.sort
    end
  end
end
