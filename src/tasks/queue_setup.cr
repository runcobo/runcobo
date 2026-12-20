require "./config"

module Runcobo::Tasks
  # Sets up the Slate shard: copies the migrations of the installed shard that
  # the project lacks, for the engine in sqlc.yaml, writes a worker entry point, a
  # job base class that gives jobs the store and the jobs dashboard, and mounts the
  # dashboard at /jobs in src/main.cr. Run it again after updating the shard to add
  # its newer migrations. Existing files are kept.
  class QueueSetup
    SHARD  = "slate"
    WORKER = {{ read_file("#{__DIR__}/templates/queue/worker.cr.template") }}
    JOB    = {{ read_file("#{__DIR__}/templates/queue/job.cr.template") }}
    BOARD  = {{ read_file("#{__DIR__}/templates/queue/dashboard.cr.template") }}

    def initialize(@config : Config, @output : IO = STDOUT, @now : Time = Time.utc)
    end

    def run
      engine = @config.engine
      source = @config.root / "lib" / SHARD / "src" / SHARD / "sql" / engine.to_s.downcase
      unless Dir.exists?(source)
        raise ArgumentError.new(
          "Add the #{SHARD} shard first:\n\n" \
          "  dependencies:\n    #{SHARD}:\n      github: runcobo/slate\n      version: ~> 0.4.0\n\n" \
          "then run shards install and bin/cobo add queue again.")
      end
      migrations = @config.root / @config.migration_directory
      existing = Dir.exists?(migrations) ? Dir.children(migrations) : [] of String
      written = 0
      steps(source).each do |suffix, content|
        if name = existing.find(&.ends_with?(suffix))
          @output.puts "  skip    #{@config.migration_directory}/#{name} (exists)"
          next
        end
        write("#{@config.migration_directory}/#{(@now + written.seconds).to_utc.to_s("%Y%m%d%H%M%S")}#{suffix}", content)
        written += 1
      end
      write("src/worker.cr", worker(engine))
      write("src/jobs/job.cr", JOB.gsub("{{module}}", module_name))
      write("src/jobs/dashboard.cr", BOARD.gsub("{{module}}", module_name))
      mounted = mount_dashboard
      @output.puts
      @output.puts "Next: add require \"#{SHARD}\" and require \"./jobs/**\" to src/app.cr after the generated queries,"
      @output.puts "run bin/cobo db migrate, then define jobs as subclasses of #{module_name}::Job."
      @output.puts "Deploy the worker with WORKERS=(worker:src/worker.cr)."
      unless mounted
        @output.puts "Mount the dashboard by adding #{module_name}::JobsDashboard.handler(store) to the handlers"
        @output.puts "in src/main.cr, before #{module_name}::RouteHandler."
      end
      @output.puts "Set SLATE_WEB_USER and SLATE_WEB_PASSWORD to open the dashboard at /jobs; until then it answers 403."
    end

    # Adds the dashboard to the handlers of src/main.cr, before the route handler, as
    # cobo init writes them. Returns false when it can't find where it goes.
    private def mount_dashboard : Bool
      path = @config.root / "src/main.cr"
      return false unless File.exists?(path)
      source = File.read(path)
      handler = "#{module_name}::JobsDashboard.handler(store)"
      if source.includes?("#{module_name}::JobsDashboard")
        @output.puts "  skip    src/main.cr (mounts the dashboard)"
        return true
      end
      route = /^([ \t]*)#{Regex.escape(module_name)}::RouteHandler\.new\(store\),[ \t]*$/m
      match = route.match(source)
      return false unless match
      File.write(path, source.sub(route) { "#{match[1]}#{handler},\n#{match[0]}" })
      @output.puts "  update  src/main.cr (mounts the dashboard at /jobs)"
      true
    end

    # The shard's migrations, named N_suffix.sql, in order: {suffix, content}.
    private def steps(source : Path) : Array({String, String})
      found = Dir.children(source).compact_map do |name|
        match = /\A(\d+)(_.+\.sql)\z/.match(name)
        match && {match[1].to_i, match[2], File.read(source / name)}
      end
      found.sort_by!(&.[0]).map { |step| {step[1], step[2]} }
    end

    private def worker(engine : Engine) : String
      WORKER.gsub("{{listen}}", engine.postgresql? ? ", listen_url: ENV[\"DATABASE_URL\"]" : "")
        .gsub("{{module}}", module_name)
    end

    # The application module, named as cobo init names it.
    private def module_name : String
      @config.name.split(/[-_]/).reject(&.empty?).map(&.capitalize).join
    end

    private def write(path : String, content : String) : Nil
      target = @config.root / path
      if File.exists?(target)
        @output.puts "  skip    #{path} (exists)"
        return
      end
      Dir.mkdir_p(target.parent)
      File.write(target, content)
      @output.puts "  create  #{path}"
    end
  end
end
