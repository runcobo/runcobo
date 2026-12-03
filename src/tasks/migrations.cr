require "./dbmate"

module Runcobo::Tasks
  class Migrations
    TABLE = "schema_migrations"

    record Options, global_args : Array(String) = [] of String, command_args : Array(String) = [] of String

    def initialize(@database : Database, @output : IO = STDOUT)
    end

    def files : Array(Path)
      settings = @database.settings
      versions = Set(String).new
      Dir.glob((settings.root / settings.migration_directory / "*.sql").to_s).sort.map do |name|
        path = Path[name]
        match = /\A(\d{14})_.+\.sql\z/.match(path.basename)
        raise ArgumentError.new("Invalid migration name: #{path.basename}") unless match
        raise ArgumentError.new("Duplicate migration version: #{match[1]}") unless versions.add?(match[1])
        path
      end
    end

    def run(url : String, operation : String, options = Options.new)
      # dbmate refuses an empty migrations directory; a new project has nothing to apply yet.
      paths = files
      return report_no_migrations if paths.empty?
      Runcobo::Tasks.temporary_directory("cobo-migrations-") do |directory|
        paths.each { |path| stage(directory, path) }
        execute(url, directory, operation, options)
      end
    end

    def status(url : String, options = Options.new)
      # dbmate only needs the filenames to compare versions. This also lets
      # developers inspect pending migrations before writing their rollback.
      paths = files
      return report_no_migrations if paths.empty?
      Runcobo::Tasks.temporary_directory("cobo-status-") do |directory|
        paths.each { |path| File.write(directory / path.basename, "") }
        execute(url, directory, "status", options)
      end
    end

    private def report_no_migrations
      @output.puts "No migrations in #{@database.settings.migration_directory}."
    end

    def stage(directory : Path, path : Path, *, schema_local : Bool = false)
      source = File.read(path)
      unless source.lchop('\u{FEFF}').matches?(/^--\s*migrate:up\b/m)
        raise ArgumentError.new("#{path.basename} must mark its sections with -- migrate:up and -- migrate:down")
      end
      if schema_local && @database.engine.postgresql? && source.matches?(/\bpublic"?\s*\.|\b(?:CREATE|DROP|ALTER)\s+SCHEMA\b|\bSET\s+(?:LOCAL\s+)?search_path\b|^\s*\\/im)
        raise ArgumentError.new("Schema replay requires unqualified, schema-local migration statements: #{path.basename}")
      end
      File.write(directory / path.basename, source)
    end

    def execute(url : String, directory : Path?, operation : String, options = Options.new)
      settings = @database.settings
      environment = @database.connection_environment.reject { |key, _| key.starts_with?("DBMATE_") }
      # Preserve the original encoding of credentials and connection options
      # when appending a default connection mode for local databases.
      query = URI.parse(url).query
      if @database.engine.postgresql? && !HTTP::Params.parse(query || "").has_key?("sslmode")
        mode = URI.encode_www_form(environment["PGSSLMODE"]? || "prefer")
        separator = query ? (query.empty? ? "" : "&") : "?"
        url = "#{url}#{separator}sslmode=#{mode}"
      end
      environment["DATABASE_URL"] = url
      dbmate = Dbmate.new(settings.root, @database.runner, environment["PATH"]?).executable
      args = ["--env-file", "/dev/null", "--migrations-table", TABLE, "--no-dump-schema"]
      args.concat(["--migrations-dir", directory.to_s]) if directory
      # dbmate supports the migration lock and application name only on PostgreSQL.
      postgresql = @database.engine.postgresql?
      if !postgresql && (option = options.global_args.find(&.starts_with?("--migration-")))
        raise ArgumentError.new("#{option.split('=', 2).first} is only available with PostgreSQL")
      end
      args << "--migration-lock" if postgresql && operation.in?("migrate", "rollback")
      args.concat(options.global_args)
      args << operation
      args << "--strict" unless operation == "wait"
      args.concat(options.command_args)
      @database.runner.run(dbmate, args, chdir: settings.root, env: environment, check: operation != "status")
    end
  end
end
