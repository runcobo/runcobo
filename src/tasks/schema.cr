require "./database"

module Runcobo::Tasks
  class Schema
    # A temporary place to replay migrations: a PostgreSQL schema in the test database,
    # a MySQL database on the test server, or a SQLite file.
    record Scratch, name : String, url : String

    def initialize(@database : Database, @output : IO = STDOUT)
      @migrations = Migrations.new(@database)
    end

    def replay(url : String, paths : Array(Path), &)
      Runcobo::Tasks.temporary_directory("cobo-schema-") do |directory|
        paths.each { |path| @migrations.stage(directory, path, schema_local: true) }
        with_scratch(url) do |scratch|
          @migrations.execute(scratch.url, directory, "migrate")
          yield scratch
        end
      end
    end

    def dump(url : String, scratch : Scratch) : String
      case @database.engine
      in .postgresql?
        schema = scratch.name
        result = @database.runner.run("pg_dump",
          ["--dbname", url, "--schema-only", "--schema", schema, "--exclude-table", "#{schema}.#{Migrations::TABLE}",
           "--no-owner", "--no-privileges", "--no-password", "--encoding=UTF8"],
          env: @database.connection_environment, capture: true)
        result.output
      in .mysql?
        @database.mysql(scratch.url, command: "mysqldump",
          extra: ["--no-data", "--skip-comments", "--no-tablespaces", "--routines", "--triggers",
                  "--ignore-table=#{scratch.name}.#{Migrations::TABLE}"]).output
      in .sqlite?
        query = <<-SQL
          SELECT sql || ';' FROM sqlite_master
          WHERE sql IS NOT NULL AND name <> '#{Migrations::TABLE}' AND name NOT LIKE 'sqlite_%'
          ORDER BY CASE type WHEN 'table' THEN 0 WHEN 'index' THEN 1 WHEN 'view' THEN 2 ELSE 3 END, name;
          SQL
        result = @database.runner.run("sqlite3", ["-batch", "-noheader", scratch.name, query],
          env: @database.connection_environment, capture: true)
        result.output
      end
    end

    def check
      paths = @migrations.files
      url = @database.database_url("test")
      Runcobo::Tasks.temporary_directory("cobo-verify-") do |directory|
        # Validate and copy every input before opening the temporary schema.
        pending = directory / "pending"
        Dir.mkdir(pending)
        paths.each { |path| @migrations.stage(pending, path, schema_local: true) }
        with_scratch(url) do |scratch|
          paths.each do |path|
            version = path.basename.split('_', 2).first
            before = structure(url, scratch)
            File.rename(pending / path.basename, directory / path.basename)
            @migrations.execute(scratch.url, directory, "migrate")
            after = structure(url, scratch)
            @migrations.execute(scratch.url, directory, "rollback")
            assert_same(before, structure(url, scratch), "Rollback #{version}")
            @migrations.execute(scratch.url, directory, "migrate")
            assert_same(after, structure(url, scratch), "Replay #{version}")
          end
        end
      end
      @output.puts "Verified #{paths.size} migrations with rollback and replay."
    end

    private def with_scratch(url : String, &)
      name = "cobo_verify_#{UUID.random.to_s.delete('-')}"
      case @database.engine
      in .postgresql?
        uri = URI.parse(url)
        params = HTTP::Params.parse(uri.query || "")
        params["search_path"] = name
        uri.query = params.to_s
        @database.psql(url, %(CREATE SCHEMA "#{name}"))
        begin
          yield Scratch.new(name, uri.to_s)
        ensure
          @database.psql(url, %(DROP SCHEMA "#{name}" CASCADE))
        end
      in .mysql?
        uri = URI.parse(url)
        uri.path = "/#{name}"
        @database.mysql(url, "CREATE DATABASE `#{name}`", database: false)
        begin
          yield Scratch.new(name, uri.to_s)
        ensure
          @database.mysql(url, "DROP DATABASE `#{name}`", database: false)
        end
      in .sqlite?
        Runcobo::Tasks.temporary_directory("cobo-sqlite-") do |directory|
          path = directory / "#{name}.sqlite3"
          File.touch(path)
          yield Scratch.new(path.to_s, "sqlite3:#{path}")
        end
      end
    end

    private def structure(url : String, scratch : Scratch) : String
      source = dump(url, scratch)
      # Updated pg_dump clients emit a new key for each dump. Match the paired
      # outer commands so their random value does not affect the comparison.
      if match = /\A((?:--[^\n]*\n|\r?\n)*)\\restrict ([a-zA-Z0-9]+)\r?\n/.match(source)
        source = source.sub(match[0], match[1])
        source = source.sub(/\\unrestrict #{match[2]}\r?\n(?=\s*\z)/, "")
      end
      source
    end

    private def assert_same(expected : String, actual : String, label : String)
      raise ArgumentError.new("#{label}: database schema differs") unless expected == actual
    end
  end
end
