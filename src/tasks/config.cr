require "path"
require "yaml"

module Runcobo::Tasks
  class ProjectTask
    include YAML::Serializable
    include YAML::Serializable::Strict

    getter command : Array(String)
    getter description : String = ""
  end

  # The database engine a project uses, read from the `engine` of its sqlc configuration.
  enum Engine
    Postgresql
    Mysql
    Sqlite

    def self.parse_sqlc(value : String) : self
      case value
      when "postgresql" then Postgresql
      when "mysql"      then Mysql
      when "sqlite"     then Sqlite
      else                   raise ArgumentError.new("Unsupported sqlc engine: #{value}")
      end
    end

    def label : String
      case self
      in Postgresql then "PostgreSQL"
      in Mysql      then "MySQL"
      in Sqlite     then "SQLite"
      end
    end
  end

  # Development configuration is separate from application runtime configuration.
  class Config
    include YAML::Serializable
    include YAML::Serializable::Strict

    @[YAML::Field(ignore: true)]
    property root : Path = Path[Dir.current]
    getter name : String
    getter database_prefix : String
    getter database_user : String? = nil
    getter database_port : Int32? = nil
    getter migration_directory : String = "db/migrations"
    getter generator_config : String = "sqlc.yaml"
    getter generator_inputs : Array(String) = ["db/migrations", "db/queries"]
    getter generator_binary : String = "bin/crsql"
    getter generated_directory : String = "src/persistence/generated"
    getter snapshot_path : String = "db/schema.snapshot.sql"
    getter secret_environment : String? = nil
    getter seed_command : Array(String) = [] of String
    getter server_command : Array(String) = ["crystal", "run", "src/main.cr"]
    getter development_environment : Hash(String, String) = {} of String => String
    getter public_base_environment : String? = nil
    getter application_entry : String? = nil
    getter tasks : Hash(String, ProjectTask) = {} of String => ProjectTask

    def initialize(@root : Path,
                   @name : String,
                   @database_prefix : String,
                   @database_user : String? = nil,
                   @database_port : Int32? = nil,
                   @migration_directory : String = "db/migrations",
                   @generator_config : String = "sqlc.yaml",
                   @generator_inputs : Array(String) = ["db/migrations", "db/queries"],
                   @generator_binary : String = "bin/crsql",
                   @generated_directory : String = "src/persistence/generated",
                   @snapshot_path : String = "db/schema.snapshot.sql",
                   @secret_environment : String? = nil,
                   @seed_command : Array(String) = [] of String,
                   @server_command : Array(String) = ["crystal", "run", "src/main.cr"],
                   @development_environment : Hash(String, String) = {} of String => String,
                   @public_base_environment : String? = nil,
                   @application_entry : String? = nil,
                   @tasks : Hash(String, ProjectTask) = {} of String => ProjectTask)
    end

    @[YAML::Field(ignore: true)]
    @engine : Engine? = nil

    # The engine from sqlc.yaml, or nil when the project has no sqlc configuration (no database).
    def engine? : Engine?
      @engine ||= begin
        path = root / generator_config
        return nil unless File.file?(path)
        engines = (YAML.parse(File.read(path))["sql"]?.try(&.as_a?) || [] of YAML::Any).map do |entry|
          entry["engine"]?.try(&.as_s?) || raise ArgumentError.new("Set engine on every sql entry in #{generator_config}")
        end.uniq
        raise ArgumentError.new("#{generator_config} must use a single database engine") if engines.size > 1
        engine = engines.first? || raise ArgumentError.new("Add an sql entry with an engine to #{generator_config}")
        Engine.parse_sqlc(engine)
      end
    end

    def engine : Engine
      engine? || raise ArgumentError.new("Database commands need #{generator_config} with an engine: postgresql, mysql or sqlite")
    end

    def self.load(root : Path) : self
      config = from_yaml(File.read(root / "runcobo.yml"))
      config.root = root.expand
      config
    end
  end
end
