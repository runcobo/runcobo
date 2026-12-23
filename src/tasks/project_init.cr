require "yaml"
require "./config"
require "./support"
require "./codegen"

module Runcobo::Tasks
  # Turns a project created by `crystal init app NAME` into a Runcobo application.
  class ProjectInit
    DATABASES = %w(postgresql mysql sqlite none)
    DRIVERS   = {
      "postgresql" => {"pg", "will/crystal-pg", "~> 0.31.0"},
      "mysql"      => {"mysql", "crystal-lang/crystal-mysql", "~> 0.18.0"},
      "sqlite"     => {"sqlite3", "crystal-lang/crystal-sqlite3", "~> 0.24.0"},
    }

    # Instructions for coding agents (https://agents.md). Kept if the project already has one.
    AGENTS_MD = "AGENTS.md"

    getter name : String
    getter module_name : String

    def initialize(@root : Path, @database : String = "postgresql", @runner = Runner.new, @output : IO = STDOUT)
      raise ArgumentError.new("--database must be one of: #{DATABASES.join(", ")}") unless DATABASES.includes?(@database)
      shard = @root / "shard.yml"
      raise ArgumentError.new("Run cobo init in a project created by crystal init app (shard.yml not found)") unless File.file?(shard)
      @name = YAML.parse(File.read(shard))["name"]?.try(&.as_s?) || raise ArgumentError.new("shard.yml has no name")
      raise ArgumentError.new("Project name must be lowercase letters, digits, - and _: #{@name}") unless /\A[a-z][a-z0-9_-]*\z/.matches?(@name)
      @module_name = @name.split(/[-_]/).reject(&.empty?).map(&.capitalize).join
    end

    def database? : Bool
      @database != "none"
    end

    def prefix : String
      @name.gsub('-', '_')
    end

    # Every file this command writes, with its content.
    def files : Hash(String, String)
      files = {
        "runcobo.yml"                   => runcobo_yml,
        "src/app.cr"                    => app_cr,
        "src/main.cr"                   => main_cr,
        "src/actions/base_action.cr"    => base_action_cr,
        "src/contracts/.gitkeep"        => "",
        "src/views/.gitkeep"            => "",
        "spec/spec_helper.cr"           => spec_helper_cr,
        "public/.gitkeep"               => "",
        "config/locales/app.en.yml"     => APP_LOCALE,
        "config/locales/rosetta.en.yml" => ROSETTA_LOCALE,
        AGENTS_MD                       => agents_md,
      }
      if database?
        files["sqlc.yaml"] = sqlc_yaml
        files["src/web/handlers.cr"] = handlers_cr
        files["db/migrations/.gitkeep"] = ""
        files["db/queries/health.sql"] = health_sql
        files["spec/store_spec.cr"] = store_spec_cr
      end
      files
    end

    def run
      placeholders = crystal_init_placeholders
      conflicts = files.keys.select { |path| File.exists?(@root / path) && !placeholders.includes?(path) }
      conflicts.delete(AGENTS_MD)
      unless conflicts.empty?
        raise ArgumentError.new("cobo init would overwrite existing files: #{conflicts.join(", ")}")
      end
      placeholders.each do |path|
        File.delete(@root / path)
        @output.puts "  remove  #{path}"
      end
      files.each do |path, content|
        if path == AGENTS_MD && File.exists?(@root / path)
          @output.puts "  skip    #{path} (exists)"
          next
        end
        Dir.mkdir_p((@root / path).parent)
        File.write(@root / path, content)
        @output.puts "  create  #{path}"
      end
      update_shard_yml
      update_gitignore
      @runner.run("shards", ["install"], chdir: @root)
      generate_queries if database?
      @output.puts
      @output.puts next_steps
    end

    # Files from `crystal init app` that are replaced only while they're unchanged.
    def crystal_init_placeholders : Array(String)
      candidates = {
        "src/#{@name}.cr"       => "# TODO: Put your code here",
        "spec/#{@name}_spec.cr" => "false.should eq(true)",
        "spec/spec_helper.cr"   => %(require "../src/#{@name}"),
      }
      candidates.compact_map do |path, marker|
        file = @root / path
        path if File.file?(file) && File.read(file).includes?(marker) && File.read(file).lines.size <= 12
      end
    end

    private def update_shard_yml
      path = @root / "shard.yml"
      source = File.read(path)
      source = source.sub("main: src/#{@name}.cr", "main: src/main.cr")
      if database?
        shard, repository, version = DRIVERS[@database]
        unless YAML.parse(source)["dependencies"]?.try(&.[shard]?)
          driver = "  #{shard}:\n    github: #{repository}\n    version: #{version}\n"
          source = add_dependency(source, driver)
        end
      end
      File.write(path, source)
      @output.puts "  update  shard.yml"
    end

    # Appends to the end of the dependencies block, after the ones already listed.
    private def add_dependency(source : String, entry : String) : String
      lines = source.lines(chomp: false)
      start = lines.index { |line| line.rstrip == "dependencies:" }
      return source.rstrip + "\n\ndependencies:\n#{entry}" unless start
      finish = start + 1
      while finish < lines.size && (lines[finish].starts_with?(' ') || lines[finish].strip.empty?)
        finish += 1
      end
      while finish > start + 1 && lines[finish - 1].strip.empty?
        finish -= 1
      end
      lines[finish - 1] += "\n" unless lines[finish - 1].ends_with?('\n')
      lines.insert(finish, entry)
      lines.join
    end

    private def update_gitignore
      path = @root / ".gitignore"
      source = File.exists?(path) ? File.read(path) : ""
      return if source.lines.includes?("/.local/")
      File.write(path, source.rstrip.empty? ? "/.local/\n" : source.rstrip + "\n/.local/\n")
      @output.puts "  update  .gitignore"
    end

    private def generate_queries
      Codegen.new(Config.load(@root), @runner, @output).generate
    rescue error : CommandError | IO::Error
      @output.puts
      @output.puts "Could not generate queries: #{error.message}"
      @output.puts "Install sqlc 1.31.1 (https://docs.sqlc.dev/en/latest/overview/install.html), then run bin/cobo generate."
    end

    private def next_steps : String
      steps = ["Next:"]
      steps << "  bin/cobo dev     # then open http://localhost:3000"
      steps << "  bin/cobo test --prepare" if database?
      steps << "  bin/cobo test" unless database?
      if @database == "postgresql" || @database == "mysql"
        steps << ""
        steps << "cobo connects to the #{@database == "mysql" ? "MySQL" : "PostgreSQL"} server on 127.0.0.1 as #{@database == "mysql" ? "root" : "postgres"};"
        steps << "set database_user and database_port in runcobo.yml if yours differs."
      end
      steps.join("\n")
    end

    APP_LOCALE     = {{ read_file("#{__DIR__}/templates/i18n/app.en.yml") }}
    ROSETTA_LOCALE = {{ read_file("#{__DIR__}/templates/i18n/rosetta.en.yml") }}

    private def agents_md : String
      {{ read_file("#{__DIR__}/templates/init/AGENTS.md") }}
    end

    private def runcobo_yml
      <<-YAML
        name: #{@name}
        database_prefix: #{prefix}   # databases: #{prefix}_development, #{prefix}_test
        secret_environment: SESSION_SECRET   # cobo dev fills it with a development secret

        YAML
    end

    private def sqlc_yaml
      <<-YAML
        version: "2"
        plugins:
          - name: crystal
            process:
              cmd: crsql
              format: json
        sql:
          - engine: #{@database}
            schema: db/migrations
            queries: db/queries
            codegen:
              - plugin: crystal
                out: src/persistence/generated
                options:
                  module: #{@module_name}::Store

        YAML
    end

    private def health_sql
      <<-SQL
        -- name: Ping :one
        SELECT 1 AS ok;

        SQL
    end

    private def app_cr
      lines = [%(require "runcobo")]
      if database?
        lines << %(require "#{DRIVERS[@database][0]}")
        lines << %(require "./persistence/generated/queries")
      end
      lines << ""
      lines << "Runcobo.i18n(default: :en)"
      lines << ""
      lines << %(require "./actions/base_action")
      lines << %(require "./web/handlers") if database?
      lines << %(require "./actions/**")
      lines << %(require "./contracts/**")
      lines.join("\n") + "\n"
    end

    private def main_cr
      return %(require "./app"\n\nRuncobo.start\n) unless database?
      <<-CRYSTAL
        require "./app"

        #{@module_name}::Store.open(ENV["DATABASE_URL"], observer: Runcobo::QueryLog.observer(#{@module_name}::Store)) do |store|
          Runcobo.start(handlers: [
            Runcobo::LogHandler.new,
            Runcobo::ErrorHandler.new,
            #{@module_name}::RouteHandler.new(store),
            Runcobo::RouteNotFoundHandler.new,
          ] of HTTP::Handler)
        end

        CRYSTAL
    end

    private def base_action_cr
      store = database? ? <<-CRYSTAL : ""

          protected def store : #{@module_name}::Store::Queries
            context.#{prefix}_store
          end
        CRYSTAL
      <<-CRYSTAL
        abstract class #{@module_name}::BaseAction < ::BaseAction#{store}
        end

        CRYSTAL
    end

    private def handlers_cr
      <<-CRYSTAL
        class HTTP::Server::Context
          property! #{prefix}_store : #{@module_name}::Store::Queries
        end

        module #{@module_name}
          # Puts the store on each request's context, where actions read it.
          class RouteHandler < Runcobo::RouteHandler
            def initialize(@store : Store::Queries)
            end

            protected def build_action(action_class : Runcobo::Action.class, context : HTTP::Server::Context) : Runcobo::Action
              context.#{prefix}_store = @store
              super
            end
          end
        end

        CRYSTAL
    end

    private def spec_helper_cr
      setup = if database?
                <<-CRYSTAL
                  TEST_DB    = DB.open(ENV["DATABASE_URL"])
                  TEST_STORE = #{@module_name}::Store::Queries.new(TEST_DB)


                  CRYSTAL
              else
                ""
              end
      handler = database? ? "#{@module_name}::RouteHandler.new(TEST_STORE)" : "Runcobo::RouteHandler.new"
      <<-CRYSTAL
        require "spec"
        # Before the application loads, so it sees the test environment even
        # when the specs run through `crystal spec` instead of `bin/cobo test`.
        ENV["RUNCOBO_ENV"] ||= "test"
        require "../src/app"

        #{setup}def dispatch(method : String, path : String, body : String? = nil, headers = HTTP::Headers.new,
                     handler : HTTP::Handler = #{handler}) : HTTP::Client::Response
          request = HTTP::Request.new(method, path, headers, body)
          io = IO::Memory.new
          response = HTTP::Server::Response.new(io)
          handler.call(HTTP::Server::Context.new(request, response))
          response.close
          HTTP::Client::Response.from_io(io.rewind)
        end

        def json_headers
          HTTP::Headers{"Content-Type" => "application/json"}
        end

        CRYSTAL
    end

    private def store_spec_cr
      <<-CRYSTAL
        require "./spec_helper"

        describe #{@module_name}::Store do
          it "connects to the test database" do
            TEST_STORE.ping.ok.should eq(1)
          end
        end

        CRYSTAL
    end
  end
end
