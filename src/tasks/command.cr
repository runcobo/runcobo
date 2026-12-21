require "option_parser"
require "./project_commands"
require "./project_init"
require "./deploy_scripts"
require "./openapi_setup"
require "./queue_setup"

module Runcobo::Tasks
  module Command
    HELP = <<-TEXT
      Set up a project created by crystal init app:
        init [--database postgresql|mysql|sqlite|none]
      Add files to a project:
        add deploy [--docker]       Write deploy/ scripts: binaries under systemd (default) or docker, behind nginx
        add openapi                 Write config/openapi/openapi.yml and swagger/ to turn on OpenAPI documents
        add queue                   Copy the Slate shard's migrations, write src/worker.cr and src/jobs/,
                                    and mount the jobs dashboard in src/main.cr
      Project commands (configured in runcobo.yml):
        dev                         Prepare the database, then build, run and rebuild on changes
        db ensure|prepare [development|test]
        db migrate|rollback|status|wait|seed|console [development|test|staging|production]
        db verify                   Verify dbmate rollback and replay in the test database
        db snapshot                 Export a read-only structure reference from migrations
        db new NAME                 Write a new migration named with the current UTC time
        db --help                   Show database commands and environment options
        task list                   List project tasks
        task run NAME [ENV] [-- arguments...]   Run a configured project task
        test [--prepare] [arguments...]  Run Crystal specs with the local test database settings
        runner FILE [ENV] [-- arguments...]    Run a Crystal script with the application loaded
        console [ENV]               Open an interactive Crystal console with the application loaded
        ENV for task, runner and console is development (default), staging or production;
        staging and production connect through STAGING_DATABASE_URL and PRODUCTION_DATABASE_URL.
        generate                    Generate typed queries with crsql
        generate --check            Compare generated queries without rewriting project files
        crsql [arguments...]        Run the bundled development generator
        crsql-build                 Build the development generator without generating queries
      Options: --root PATH          Use another project directory
      TEXT

    DB_HELP = <<-TEXT
      Usage: cobo [--root PATH] db COMMAND [ENV] [options]

      Database commands:
        new NAME          Write db/migrations/<UTC time>_NAME.sql with empty up and down sections
        ensure [ENV]      Create the selected database on its server if needed
        prepare [ENV]     Run ensure, then apply pending migrations; seed a development database it created
        migrate [ENV]     Apply pending migrations to an existing database
        status [ENV]      Show applied, pending and missing migrations
        rollback [ENV]    Roll back the most recent migration
        wait [ENV]        Wait for the database server to become available
        seed [ENV]        Run the configured seed command
        console [ENV]     Open psql, mysql or sqlite3 on the selected database
        verify            Check rollback and replay in a temporary schema, database or file
        snapshot          Export a read-only structure snapshot from migrations using the test database

      The engine (postgresql, mysql or sqlite) comes from sqlc.yaml.
      ENV defaults to development. All commands with ENV accept development or test.
      migrate, rollback, status, wait, seed and console also accept staging and production.
      Use STAGING_DATABASE_URL and PRODUCTION_DATABASE_URL.
      verify and snapshot always use test.
      Local databases live on a server you run (a file for SQLite).
      Use prepare to create a local database and migrate it.
      Use migrate when the database already exists. It does not create the database.
      prepare (and cobo dev) seed a development database only when they create it;
      run seed to load seed data again.
      status and console connect to an existing database without preparing it.
      Run cobo db migrate --help (or rollback, status, wait) for dbmate options.
      TEXT

    def self.run(arguments : Array(String), root = Path[Dir.current])
      args = arguments.dup
      if args.first? == "--root"
        args.shift
        root = Path[args.shift? || raise ArgumentError.new("--root requires a path")].expand
      end
      command = args.shift?
      return STDOUT.puts(HELP) if command.nil? || %w(--help -h help).includes?(command)
      case command
      when "init"
        database = "postgresql"
        until args.empty?
          case option = args.shift
          when "--database"                 then database = args.shift? || raise ArgumentError.new("--database requires a value")
          when .starts_with?("--database=") then database = option.lchop("--database=")
          else                                   raise ArgumentError.new("Usage: cobo init [--database postgresql|mysql|sqlite|none]")
          end
        end
        ProjectInit.new(root, database).run
      when "add"
        usage = "Usage: cobo add deploy [--docker] | cobo add openapi | cobo add queue"
        target = args.shift?
        if target == "queue"
          raise ArgumentError.new(usage) unless args.empty?
          return QueueSetup.new(Config.load(root)).run
        end
        if target == "openapi"
          raise ArgumentError.new(usage) unless args.empty?
          return OpenAPISetup.new(root).run
        end
        raise ArgumentError.new(usage) unless target == "deploy"
        mode = "binary"
        until args.empty?
          case args.shift
          when "--docker" then mode = "docker"
          else                 raise ArgumentError.new(usage)
          end
        end
        DeployScripts.new(root, mode).run
      when "db"
        operation = args.shift? || raise ArgumentError.new("db requires an operation")
        if %w(--help -h help).includes?(operation)
          raise ArgumentError.new("Unexpected arguments") unless args.empty?
          return STDOUT.puts(DB_HELP)
        end
        if %w(migrate rollback status wait).includes?(operation)
          return run_migration_command(operation, args, root)
        elsif operation == "new"
          name = args.shift? || raise ArgumentError.new("Usage: cobo db new NAME")
          raise ArgumentError.new("Unexpected arguments") unless args.empty?
          path = Database.new(Config.load(root)).new_migration(name)
          return STDOUT.puts("  create  #{path.relative_to(root)}")
        elsif %w(verify snapshot).includes?(operation)
          raise ArgumentError.new("Unexpected arguments") unless args.empty?
        else
          raise ArgumentError.new("Unknown database operation: #{operation}") unless %w(ensure prepare seed console).includes?(operation)
          kind = args.shift? || "development"
          kinds = operation.in?("seed", "console") ? Database::LOCAL_KINDS + Database::DEPLOYMENT_KINDS : Database::LOCAL_KINDS
          raise ArgumentError.new("Unsupported database environment for db #{operation}: #{kind}") unless kinds.includes?(kind)
          raise ArgumentError.new("Unexpected arguments") unless args.empty?
        end
        database = Database.new(Config.load(root))
        case operation
        when "ensure" then database.ensure_database(kind.not_nil!)
        when "prepare"
          # A development database it creates is seeded with what cobo dev would set.
          database.prepare(kind.not_nil!, kind == "development" ? Server.new(database).environment : nil)
        when "seed"    then database.seed(kind.not_nil!)
        when "console" then database.console(kind.not_nil!)
        when "verify"
          database.ensure_database("test")
          Schema.new(database).check
        when "snapshot"
          database.ensure_database("test")
          SchemaSnapshot.new(database).generate
        end
      when "dev"
        raise ArgumentError.new("Unexpected arguments") unless args.empty?
        Server.new(Database.new(Config.load(root))).run
      when "task"
        run_task_command(args, root)
      when "test"
        prepare = args.first? == "--prepare"
        args.shift if prepare
        project(root).test(args, prepare: prepare)
      when "runner"
        file = args.shift? || raise ArgumentError.new("Usage: cobo runner FILE [ENV] [-- arguments...]")
        kind = take_environment(args)
        args.shift if args.first? == "--"
        project(root).runner(file, args, kind)
      when "console"
        kind = take_environment(args)
        raise ArgumentError.new("Unexpected arguments") unless args.empty?
        project(root).console(kind)
      when "generate"
        raise ArgumentError.new("Unexpected arguments") unless args.empty? || args == ["--check"]
        generator = Codegen.new(Config.load(root))
        args.empty? ? generator.generate : generator.check
      when "crsql", "crsql-build"
        raise ArgumentError.new("Unexpected arguments") if command == "crsql-build" && !args.empty?
        generator = Codegen.new(Config.load(root))
        command == "crsql-build" ? generator.build : generator.run(args)
      else
        raise ArgumentError.new("Unknown command: #{command}")
      end
    end

    private def self.run_migration_command(operation : String, args : Array(String), root : Path)
      global_args = [] of String
      command_args = [] of String
      wait = false
      show_help = false
      environments = "development|test|staging|production"
      parser = OptionParser.parse(args) do |options|
        options.banner = "Usage: cobo [--root PATH] db #{operation} [#{environments}] [options]"
        unless operation == "wait"
          options.on("--wait", "Wait for the database server first") { wait = true }
          options.on("--strict", "Enforce strict migration checks (already enabled)") { }
        end
        options.on("--wait-timeout TIME", "Maximum wait for the server (default 60s)") do |value|
          wait = true
          global_args << "--wait-timeout=#{value}"
        end
        options.on("--wait-interval TIME", "Time between connection attempts (default 1s)") do |value|
          wait = true
          global_args << "--wait-interval=#{value}"
        end
        if operation.in?("migrate", "rollback")
          options.on("-v", "--verbose", "Print the result of each migration statement") { command_args << "--verbose" }
          options.on("--migration-lock-timeout TIME", "Maximum wait for the migration lock (default 5m)") do |value|
            global_args << "--migration-lock-timeout=#{value}"
          end
          options.on("--migration-application-name", "Include the migration version in the connection's application name") do
            global_args << "--migration-application-name"
          end
        elsif operation == "status"
          options.on("--exit-code", "Exit with status 1 if there are pending migrations") { command_args << "--exit-code" }
          options.on("--quiet", "Suppress status output and imply --exit-code") { command_args << "--quiet" }
        end
        options.on("-h", "--help", "Show command help") { show_help = true }
        options.invalid_option { |option| raise ArgumentError.new("Unknown option for db #{operation}: #{option.split('=', 2).first}") }
        options.missing_option { |option| raise ArgumentError.new("Missing value for #{option}") }
      end
      return STDOUT.puts(parser) if show_help

      kind = args.shift? || "development"
      Database.validate_migration_kind(kind, operation)
      raise ArgumentError.new("Unexpected arguments") unless args.empty?
      global_args << "--wait" if wait && operation != "wait"
      options = Migrations::Options.new(global_args, command_args)
      database = Database.new(Config.load(root))
      case operation
      when "migrate"  then database.migrate(kind, options)
      when "rollback" then database.rollback(kind, options)
      when "status"   then database.status(kind, options)
      when "wait"     then database.wait(kind, options)
      end
    end

    # An environment named right after the command, before any `--`.
    private def self.take_environment(args : Array(String)) : String
      ProjectCommands::KINDS.includes?(args.first?) ? args.shift : "development"
    end

    private def self.project(root : Path) : ProjectCommands
      ProjectCommands.new(Database.new(Config.load(root)))
    end

    private def self.run_task_command(args : Array(String), root : Path)
      case operation = args.shift?
      when "--help", "-h", "help"
        raise ArgumentError.new("Unexpected arguments") unless args.empty?
        STDOUT.puts("Usage: cobo task list | cobo task run NAME [development|staging|production] [-- arguments...]")
      when "list"
        raise ArgumentError.new("Unexpected arguments") unless args.empty?
        project(root).list_tasks
      when "run"
        name = args.shift? || raise ArgumentError.new("task run requires a task name")
        kind = take_environment(args)
        args.shift if args.first? == "--"
        project(root).run_task(name, args, kind)
      else
        raise ArgumentError.new("Unknown task operation: #{operation || "(missing)"}; see cobo task --help")
      end
    end
  end
end
