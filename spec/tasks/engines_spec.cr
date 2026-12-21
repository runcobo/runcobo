require "./spec_helper"

module EngineSpec
  def self.project(root : Path, engine : String?, user : String? = nil, port : Int32? = nil) : Runcobo::Tasks::Config
    if engine
      File.write(root / "sqlc.yaml", <<-YAML)
        version: "2"
        sql:
          - engine: #{engine}
            schema: db/migrations
            queries: db/queries
        YAML
    end
    Runcobo::Tasks::Config.new(root, "sample", "sample", user, port)
  end
end

describe Runcobo::Tasks::Config do
  it "reads the database engine from the sqlc configuration" do
    Runcobo::Tasks.temporary_directory("engine-spec-") do |root|
      EngineSpec.project(root, nil).engine?.should be_nil
      expect_raises(ArgumentError, "Database commands need sqlc.yaml") { EngineSpec.project(root, nil).engine }
      EngineSpec.project(root, "postgresql").engine.should eq(Runcobo::Tasks::Engine::Postgresql)
      EngineSpec.project(root, "mysql").engine.should eq(Runcobo::Tasks::Engine::Mysql)
      EngineSpec.project(root, "sqlite").engine.should eq(Runcobo::Tasks::Engine::Sqlite)
      expect_raises(ArgumentError, "Unsupported sqlc engine: oracle") { EngineSpec.project(root, "oracle").engine }
      File.write(root / "sqlc.yaml", "version: \"2\"\nsql:\n  - engine: mysql\n  - engine: sqlite\n")
      expect_raises(ArgumentError, "single database engine") { Runcobo::Tasks::Config.new(root, "sample", "sample").engine }
      File.write(root / "sqlc.yaml", "version: \"2\"\nsql:\n  - schema: db/migrations\n")
      expect_raises(ArgumentError, "Set engine on every sql entry") { Runcobo::Tasks::Config.new(root, "sample", "sample").engine }
    end
  end

  it "loads a configuration without PostgreSQL connection settings" do
    Runcobo::Tasks.temporary_directory("engine-spec-") do |root|
      File.write(root / "runcobo.yml", "name: sample\ndatabase_prefix: sample\n")
      config = Runcobo::Tasks::Config.load(root)
      config.database_user.should be_nil
      config.database_port.should be_nil
    end
  end
end

describe "MySQL databases" do
  it "connects to an existing local server for development and test" do
    Runcobo::Tasks.temporary_directory("mysql-spec-") do |root|
      database = Runcobo::Tasks::Database.new(EngineSpec.project(root, "mysql"))
      database.database_url("test", {} of String => String).should eq("mysql://root@127.0.0.1:3306/sample_test")
      custom = Runcobo::Tasks::Database.new(EngineSpec.project(root, "mysql", "app", 3307))
      custom.database_url("development", {} of String => String).should eq("mysql://app@127.0.0.1:3307/sample_development")

      allowed = "mysql://app:p%40ss@localhost:3306/sample_test"
      database.database_url("test", {"TEST_DATABASE_URL" => allowed}).should eq(allowed)
      %w(mysql://app@db.example/sample_test mysql://app@127.0.0.1/sample_development mysql://app@127.0.0.1/sample_test?tls=false
        postgresql://app@127.0.0.1/sample_test).each do |url|
        expect_raises(ArgumentError, "dedicated local sample_test database") { database.database_url("test", {"TEST_DATABASE_URL" => url}) }
      end
    end
  end

  it "verifies TLS for deployments unless the URL chooses a mode" do
    Runcobo::Tasks.temporary_directory("mysql-spec-") do |root|
      database = Runcobo::Tasks::Database.new(EngineSpec.project(root, "mysql"))
      database.migration_database_url("production", "migrate", {"PRODUCTION_DATABASE_URL" => "mysql://app:secret@db.example:3306/blog"})
        .should eq("mysql://app:secret@db.example:3306/blog?tls=true")
      database.migration_database_url("staging", "status", {"STAGING_DATABASE_URL" => "mysql://app@db.example/blog?tls=skip-verify"})
        .should eq("mysql://app@db.example/blog?tls=skip-verify")
      %w(mysql:///blog mysql://db.example mysql://db.example/blog?tls=maybe mysql://db.example/blog?parseTime=true
        mysql://db.example/blog#fragment).each do |url|
        expect_raises(ArgumentError, "must specify a MySQL host and database") do
          database.migration_database_url("production", "status", {"PRODUCTION_DATABASE_URL" => url})
        end
      end
    end
  end

  it "creates databases with the MySQL client without exposing the password" do
    Runcobo::Tasks.temporary_directory("mysql-spec-") do |root|
      runner = TaskSpec::FakeRunner.new
      options = [] of String
      runner.handler = ->(call : TaskSpec::Call) do
        file = call[:args].first.lchop("--defaults-extra-file=")
        options << File.read(file)
        File.info(file).permissions.value.should eq(0o600)
        Runcobo::Tasks::Result.new(0)
      end
      database = Runcobo::Tasks::Database.new(EngineSpec.project(root, "mysql"), runner)
      env = {"TEST_DATABASE_URL" => "mysql://app:p%40ss@127.0.0.1:3307/sample_test"}
      previous = ENV["TEST_DATABASE_URL"]?
      ENV["TEST_DATABASE_URL"] = env["TEST_DATABASE_URL"]
      begin
        database.ensure_database("test").should eq(env["TEST_DATABASE_URL"])
      ensure
        previous ? (ENV["TEST_DATABASE_URL"] = previous) : ENV.delete("TEST_DATABASE_URL")
      end
      runner.calls.size.should eq(2)
      runner.calls.map(&.[:command]).should eq(%w(mysql mysql))
      runner.calls.first[:args].last.should eq("SELECT 1 FROM INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME = 'sample_test'")
      call = runner.calls.last
      call[:args][1..].should eq(["--protocol=TCP", "--host=127.0.0.1", "--port=3307", "--user=app", "--batch", "--skip-column-names",
                                  "--execute", "CREATE DATABASE IF NOT EXISTS `sample_test`"])
      call[:args].join(" ").should_not contain("p@ss")
      options.should eq([%([client]\npassword="p@ss"\n)] * 2)
      File.exists?(Path[call[:args].first.lchop("--defaults-extra-file=")]).should be_false
    end
  end

  it "runs dbmate without PostgreSQL connection options" do
    Runcobo::Tasks.temporary_directory("mysql-spec-") do |root|
      TaskSpec.migration(root)
      runner = TaskSpec::FakeRunner.new
      database = Runcobo::Tasks::Database.new(EngineSpec.project(root, "mysql"), runner)
      TaskSpec.with_dbmate_on_path(root) { database.migrate("test") }
      runner.calls.first[:env].not_nil!["DATABASE_URL"].should eq("mysql://root@127.0.0.1:3306/sample_test")
      runner.calls.first[:args].should_not contain("--migration-lock")
      options = Runcobo::Tasks::Migrations::Options.new(["--migration-lock-timeout=2m"])
      expect_raises(ArgumentError, "--migration-lock-timeout is only available with PostgreSQL") do
        TaskSpec.with_dbmate_on_path(root) { database.migrate("test", options) }
      end
    end
  end

  it "verifies migrations in a temporary database that is always dropped" do
    Runcobo::Tasks.temporary_directory("mysql-spec-") do |root|
      TaskSpec.migration(root)
      runner = TaskSpec::FakeRunner.new
      runner.handler = ->(call : TaskSpec::Call) do
        File.basename(call[:command]) == "dbmate" ? Runcobo::Tasks::Result.new(1, error: "migration failed") : Runcobo::Tasks::Result.new(0)
      end
      database = Runcobo::Tasks::Database.new(EngineSpec.project(root, "mysql"), runner)
      TaskSpec.with_dbmate_on_path(root) do
        expect_raises(Runcobo::Tasks::CommandError, "migration failed") { Runcobo::Tasks::Schema.new(database).check }
      end
      create = runner.calls.first[:args].last
      create.should match(/\ACREATE DATABASE `cobo_verify_[0-9a-f]{32}`\z/)
      runner.calls[1][:command].should eq("mysqldump")
      runner.calls.find! { |call| File.basename(call[:command]) == "dbmate" }[:env].not_nil!["DATABASE_URL"]
        .should eq("mysql://root@127.0.0.1:3306/#{create[/cobo_verify_\w+/]}")
      runner.calls.last[:args].last.should eq(create.sub("CREATE", "DROP"))
    end
  end
end

describe "SQLite databases" do
  it "keeps local database files in the project" do
    Runcobo::Tasks.temporary_directory("sqlite-spec-") do |root|
      database = Runcobo::Tasks::Database.new(EngineSpec.project(root, "sqlite"))
      url = database.database_url("development", {} of String => String)
      url.should eq("sqlite3:./.local/sqlite/sample_development.sqlite3")
      database.sqlite_path(url).should eq(root.expand / ".local/sqlite/sample_development.sqlite3")
      database.database_url("test", {"TEST_DATABASE_URL" => "sqlite3:/var/tmp/sample_test.db"}).should eq("sqlite3:/var/tmp/sample_test.db")
      %w(sqlite3:./sample.sqlite3 sqlite3://./sample_test.sqlite3 sqlite3:./sample_test.sqlite3?mode=ro sqlite:./sample_test.sqlite3
        sqlite3:./.local/sqlite/).each do |value|
        expect_raises(ArgumentError, "sample_test database file") { database.database_url("test", {"TEST_DATABASE_URL" => value}) }
      end
      database.migration_database_url("production", "migrate", {"PRODUCTION_DATABASE_URL" => "sqlite3:/srv/app/production.sqlite3"})
        .should eq("sqlite3:/srv/app/production.sqlite3")
      expect_raises(ArgumentError, "must specify a SQLite database file") do
        database.migration_database_url("production", "migrate", {"PRODUCTION_DATABASE_URL" => "sqlite3://host/production.sqlite3"})
      end
    end
  end

  it "creates the database file without a server" do
    Runcobo::Tasks.temporary_directory("sqlite-spec-") do |root|
      runner = TaskSpec::FakeRunner.new
      database = Runcobo::Tasks::Database.new(EngineSpec.project(root, "sqlite"), runner)
      previous = ENV.delete("DEVELOPMENT_DATABASE_URL")
      begin
        database.create_database("development").should be_true
        database.create_database("development").should be_false
      ensure
        ENV["DEVELOPMENT_DATABASE_URL"] = previous if previous
      end
      File.size(root / ".local/sqlite/sample_development.sqlite3").should eq(0)
      runner.calls.should be_empty
    end
  end

  it "verifies migrations in a temporary file that is removed afterwards" do
    Runcobo::Tasks.temporary_directory("sqlite-spec-") do |root|
      TaskSpec.migration(root)
      runner = TaskSpec::FakeRunner.new
      runner.handler = ->(call : TaskSpec::Call) do
        File.basename(call[:command]) == "dbmate" ? Runcobo::Tasks::Result.new(1, error: "migration failed") : Runcobo::Tasks::Result.new(0)
      end
      database = Runcobo::Tasks::Database.new(EngineSpec.project(root, "sqlite"), runner)
      TaskSpec.with_dbmate_on_path(root) do
        expect_raises(Runcobo::Tasks::CommandError, "migration failed") { Runcobo::Tasks::Schema.new(database).check }
      end
      runner.calls.first[:command].should eq("sqlite3")
      scratch = runner.calls.first[:args][2]
      runner.calls[1][:env].not_nil!["DATABASE_URL"].should eq("sqlite3:#{scratch}")
      File.exists?(scratch).should be_false
    end
  end
end
