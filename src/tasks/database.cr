require "uri"
require "http/params"
require "./config"
require "./support"
require "./migrations"

module Runcobo::Tasks
  # A development database was created, but migrating or seeding it failed, so its
  # seeds were not loaded; later runs find the database and don't seed it again.
  class SeedsNotLoaded < Exception
    def initialize(cause : Exception)
      super("#{cause.message}\nThe new development database has no seed data: fix the error, then run bin/cobo db seed.", cause)
    end
  end

  class Database
    LOCAL_KINDS          = %w(development test)
    DEPLOYMENT_KINDS     = %w(staging production)
    SAFE_OPTIONS         = %w(application_name connect_timeout sslmode)
    DEPLOYMENT_OPTIONS   = SAFE_OPTIONS + %w(sslrootcert sslcert sslkey sslcrl target_session_attrs)
    CONNECTION_OVERRIDES = %w(PGHOST PGHOSTADDR PGPORT PGDATABASE PGSERVICE PGSERVICEFILE PGOPTIONS MYSQL_HOST MYSQL_TCP_PORT MYSQL_UNIX_PORT)
    MYSQL_TLS_MODES      = %w(true false skip-verify preferred)
    getter settings : Config, runner : Runner

    def initialize(@settings : Config, @runner = Runner.new)
      raise ArgumentError.new("Invalid database prefix") unless /\A[a-z_][a-z0-9_]*\z/.matches?(settings.database_prefix)
      if port = settings.database_port
        raise ArgumentError.new("Invalid database port") unless (1..65535).includes?(port)
      end
    end

    def engine : Engine
      settings.engine
    end

    def local : Path
      settings.root / ".local"
    end

    def database_name(kind : String) : String
      "#{settings.database_prefix}_#{kind}"
    end

    def default_database_url(kind : String) : String
      name = database_name(kind)
      case engine
      in .postgresql? then "postgresql://#{settings.database_user || "postgres"}@127.0.0.1:#{settings.database_port || 5432}/#{name}"
      in .mysql?      then "mysql://#{settings.database_user || "root"}@127.0.0.1:#{settings.database_port || 3306}/#{name}"
      in .sqlite?     then "sqlite3:./.local/sqlite/#{name}.sqlite3"
      end
    end

    def database_url(kind : String, environment = ENV.to_h) : String
      raise ArgumentError.new("Unsupported local database kind") unless LOCAL_KINDS.includes?(kind)
      key = kind == "test" ? "TEST_DATABASE_URL" : "DEVELOPMENT_DATABASE_URL"
      value = environment[key]? || default_database_url(kind)
      name = database_name(kind)
      begin
        uri = URI.parse(value)
        valid = case engine
                in .postgresql?
                  postgres_connection?(uri) && %w(127.0.0.1 localhost).includes?(uri.host) &&
                    uri.path == "/#{name}" && connection_options?(uri, SAFE_OPTIONS)
                in .mysql?
                  mysql_connection?(uri) && %w(127.0.0.1 localhost).includes?(uri.host) &&
                    uri.path == "/#{name}" && uri.query.nil?
                in .sqlite?
                  sqlite_connection?(uri) && File.basename(uri.path, File.extname(uri.path)) == name
                end
      rescue URI::Error | ArgumentError
        valid = false
      end
      target = engine.sqlite? ? "#{name} database file" : "#{name} database"
      raise ArgumentError.new("#{key} must identify the dedicated local #{target} without connection-target overrides") unless valid
      value
    end

    def self.validate_migration_kind(kind : String, operation : String)
      unless LOCAL_KINDS.includes?(kind) || DEPLOYMENT_KINDS.includes?(kind)
        raise ArgumentError.new("Expected a database environment: development, test, staging or production")
      end
    end

    def migration_database_url(kind : String, operation : String, environment = ENV.to_h) : String
      Database.validate_migration_kind(kind, operation)
      return database_url(kind, environment) if LOCAL_KINDS.includes?(kind)

      key = kind == "staging" ? "STAGING_DATABASE_URL" : "PRODUCTION_DATABASE_URL"
      value = environment[key]?.try(&.presence) || raise ArgumentError.new("Set #{key} to the #{kind} database connection")
      return mysql_deployment_url(key, value) if engine.mysql?
      return sqlite_deployment_url(key, value) if engine.sqlite?
      begin
        uri = URI.parse(value)
        params = HTTP::Params.parse(uri.query || "")
        sslmode = params["sslmode"]?
        valid = postgres_connection?(uri) && !value.matches?(/[[:space:][:cntrl:]]|%(?![0-9a-fA-F]{2})/) &&
                !!uri.host.try(&.presence) && uri.path.matches?(/\A\/[^\/]+\z/) &&
                connection_options?(uri, DEPLOYMENT_OPTIONS) &&
                (sslmode.nil? || %w(disable allow prefer require verify-ca verify-full).includes?(sslmode))
      rescue URI::Error | ArgumentError
        valid = false
      end
      unless valid
        raise ArgumentError.new("#{key} must specify a PostgreSQL host and database without connection-target overrides")
      end
      return value if sslmode
      query = uri.not_nil!.query
      separator = query ? (query.empty? ? "" : "&") : "?"
      "#{value}#{separator}sslmode=verify-full"
    end

    # MySQL deployments verify the server certificate unless the URL chooses a `tls` mode.
    private def mysql_deployment_url(key : String, value : String) : String
      begin
        uri = URI.parse(value)
        tls = HTTP::Params.parse(uri.query || "")["tls"]?
        valid = mysql_connection?(uri) && !value.matches?(/[[:space:][:cntrl:]]|%(?![0-9a-fA-F]{2})/) &&
                !!uri.host.try(&.presence) && uri.path.matches?(/\A\/[^\/]+\z/) &&
                connection_options?(uri, %w(tls)) && (tls.nil? || MYSQL_TLS_MODES.includes?(tls))
      rescue URI::Error | ArgumentError
        valid = false
      end
      raise ArgumentError.new("#{key} must specify a MySQL host and database without connection-target overrides") unless valid
      return value if tls
      query = uri.not_nil!.query
      separator = query ? (query.empty? ? "" : "&") : "?"
      "#{value}#{separator}tls=true"
    end

    private def sqlite_deployment_url(key : String, value : String) : String
      begin
        valid = sqlite_connection?(URI.parse(value))
      rescue URI::Error | ArgumentError
        valid = false
      end
      raise ArgumentError.new("#{key} must specify a SQLite database file, such as sqlite3:/var/lib/app/production.sqlite3") unless valid
      value
    end

    private def mysql_connection?(uri : URI) : Bool
      uri.scheme == "mysql" && uri.fragment.nil? && (uri.port.nil? || (1..65535).includes?(uri.port.not_nil!))
    end

    # `sqlite3:relative/path` or `sqlite3:/absolute/path`; a host would be read differently by dbmate and the driver.
    private def sqlite_connection?(uri : URI) : Bool
      uri.scheme == "sqlite3" && uri.host.nil? && uri.query.nil? && uri.fragment.nil? &&
        !uri.path.empty? && !uri.path.ends_with?('/')
    end

    # The database file of a SQLite URL, resolved from the project root.
    def sqlite_path(url : String) : Path
      Path[URI.parse(url).path].expand(settings.root)
    end

    private def postgres_connection?(uri : URI) : Bool
      %w(postgresql postgres).includes?(uri.scheme) && uri.fragment.nil? &&
        (uri.port.nil? || (1..65535).includes?(uri.port.not_nil!))
    end

    private def connection_options?(uri : URI, allowed : Array(String)) : Bool
      query = uri.query || ""
      return true if query.empty?
      return false unless query.split('&').all? { |pair| pair.includes?('=') && !/%(?![0-9a-fA-F]{2})/.matches?(pair) }

      names = Set(String).new
      HTTP::Params.parse(query).each do |name, _|
        return false unless allowed.includes?(name) && names.add?(name)
      end
      true
    end

    def connection_environment(environment = ENV.to_h) : Hash(String, String)
      environment.reject { |key, _| CONNECTION_OVERRIDES.includes?(key) }
    end

    def psql(url : String, source : String? = nil, *, capture : Bool = true) : Result
      args = ["-X", "--set=ON_ERROR_STOP=1", "--no-password", "--tuples-only", "--no-align", url]
      args.concat(["--command", source]) if source
      runner.run("psql", args, env: connection_environment, capture: capture, quiet: !capture)
    end

    # Runs the MySQL client against a server from a URL. The password, if any, is passed
    # in a private option file rather than on the command line.
    def mysql(url : String, source : String? = nil, *, database : Bool = true, command = "mysql",
              extra : Array(String) = [] of String, capture : Bool = true, input : Process::Stdio = Process::Redirect::Close) : Result
      uri = URI.parse(url)
      Runcobo::Tasks.temporary_directory("cobo-mysql-") do |directory|
        options = directory / "client.cnf"
        password = uri.password.try { |value| URI.decode(value) } || ""
        File.write(options, "[client]\npassword=#{password.inspect}\n", perm: 0o600)
        args = ["--defaults-extra-file=#{options}", "--protocol=TCP", "--host=#{uri.host}",
                "--port=#{uri.port || 3306}", "--user=#{URI.decode(uri.user || "root")}"]
        args.concat(["--batch", "--skip-column-names"]) if command == "mysql" && capture
        args.concat(extra)
        args << uri.path.lchop('/') if database
        args.concat(["--execute", source]) if source
        runner.run(command, args, env: connection_environment, capture: capture, input: input)
      end
    end

    def migrate(kind : String, options = Migrations::Options.new)
      Migrations.new(self).run(migration_database_url(kind, "migrate"), "migrate", options)
    end

    def status(kind : String, options = Migrations::Options.new)
      Migrations.new(self).status(migration_database_url(kind, "status"), options)
    end

    def wait(kind : String, options = Migrations::Options.new)
      Migrations.new(self).execute(migration_database_url(kind, "wait"), nil, "wait", options)
    end

    def console(kind : String)
      url = url_for(kind)
      case engine
      when .mysql?
        return mysql(url, capture: false, input: Process::Redirect::Inherit)
      when .sqlite?
        return runner.run("sqlite3", [sqlite_path(url).to_s], env: connection_environment, chdir: settings.root, input: Process::Redirect::Inherit)
      end
      environment = connection_environment
      if credentials = /\A(postgres(?:ql)?:\/\/[^:\/@]*):([^\/@]*)@/.match(url)
        environment["PGPASSWORD"] = URI.decode(credentials[2])
        url = url.sub(credentials[0], credentials[1] + "@")
      end
      runner.run("psql", ["-X", "--dbname", url], env: environment, chdir: settings.root, input: Process::Redirect::Inherit)
    end

    def ensure_database(kind : String) : String
      create_database(kind)
      database_url(kind)
    end

    # Creates the local database unless it exists. True when this call created it.
    def create_database(kind : String) : Bool
      url = database_url(kind)
      name = database_name(kind)
      case engine
      when .mysql?
        exists = mysql(url, "SELECT 1 FROM INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME = '#{name}'", database: false)
        return false unless exists.output.strip.empty?
        mysql(url, "CREATE DATABASE IF NOT EXISTS `#{name}`", database: false)
        return true
      when .sqlite?
        path = sqlite_path(url)
        return false if File.exists?(path)
        Dir.mkdir_p(path.parent)
        File.touch(path)
        return true
      end
      # Connect to the server's maintenance database to create the dedicated one.
      maintenance = URI.parse(url)
      maintenance.path = "/postgres"
      exists = psql(maintenance.to_s, "SELECT 1 FROM pg_database WHERE datname = '#{name}'").output.strip
      return false unless exists.empty?
      psql(maintenance.to_s, %(CREATE DATABASE "#{name}"))
      true
    end

    # Creates the database if needed and applies pending migrations. A development
    # database it creates is then seeded, as Rails' db:prepare does, with
    # *seed_environment* if given. True when it created the database.
    def prepare(kind : String, seed_environment : Hash(String, String)? = nil) : Bool
      created = create_database(kind)
      seeds = created && kind == "development" && !settings.seed_command.empty?
      begin
        migrate(kind)
        seed(kind, seed_environment) if seeds
      rescue error
        # Later runs find the database and skip the seeds, so say how to load them.
        raise error unless seeds
        raise SeedsNotLoaded.new(error)
      end
      created
    end

    def rollback(kind : String, options = Migrations::Options.new)
      Migrations.new(self).run(migration_database_url(kind, "rollback"), "rollback", options)
    end

    # Writes an empty migration named with the current UTC time, as dbmate new does.
    def new_migration(name : String, now : Time = Time.utc) : Path
      unless name.matches?(/\A[a-z][a-z0-9_]*\z/)
        raise ArgumentError.new("Migration names are lowercase letters, digits and _, such as create_posts: #{name}")
      end
      directory = settings.root / settings.migration_directory
      if Dir.exists?(directory) && (existing = Dir.children(directory).find(&.ends_with?("_#{name}.sql")))
        raise ArgumentError.new("#{settings.migration_directory}/#{existing} already exists")
      end
      Dir.mkdir_p(directory)
      path = directory / "#{now.to_utc.to_s("%Y%m%d%H%M%S")}_#{name}.sql"
      File.write(path, "-- migrate:up\n\n\n-- migrate:down\n\n")
      path
    end

    # A local database, or staging or production through their *_DATABASE_URL.
    def url_for(kind : String, environment = ENV.to_h) : String
      DEPLOYMENT_KINDS.includes?(kind) ? migration_database_url(kind, "migrate", environment) : database_url(kind, environment)
    end

    def seed(kind : String, inherited : Hash(String, String)? = nil)
      environment = inherited.try(&.dup) || connection_environment
      environment["RUNCOBO_ENV"] = kind
      environment["DATABASE_URL"] = url_for(kind)
      command = settings.seed_command
      return if command.empty?
      runner.run(command.first, command[1..], env: environment, chdir: settings.root)
    end
  end
end
