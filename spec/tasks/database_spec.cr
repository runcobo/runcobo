require "./spec_helper"

describe Runcobo::Tasks::Database do
  it "accepts only the same independent local database targets as application tests" do
    examples = JSON.parse(File.read(TaskSpec::ROOT / "spec/tasks/fixtures/database_urls.json")).as_a
    database = Runcobo::Tasks::Database.new(TaskSpec.settings(TaskSpec::PROJECT))
    examples.each do |example|
      environment = {"TEST_DATABASE_URL" => example["url"].as_s, "DATABASE_URL" => "postgresql://remote/production"}
      if example["allowed"].as_bool
        database.database_url("test", environment).should eq(example["url"].as_s)
      else
        expect_raises(ArgumentError) { database.database_url("test", environment) }
      end
    end
  end

  it "uses injected project names and ports rather than application constants" do
    settings = Runcobo::Tasks::Config.new(TaskSpec::PROJECT, "example", "example", "tester", 55678)
    database = Runcobo::Tasks::Database.new(settings)
    database.database_url("test", {} of String => String).should eq("postgresql://tester@127.0.0.1:55678/example_test")
    expect_raises(ArgumentError) { database.database_url("test", {"TEST_DATABASE_URL" => "postgresql://localhost/sample_test"}) }
    database.connection_environment({"PGHOST" => "remote", "PGDATABASE" => "production", "PATH" => "/bin", "PGPASSWORD" => "fixture"}).should eq({"PATH" => "/bin", "PGPASSWORD" => "fixture"})
  end

  it "uses explicit deployment connections for migration commands without relaxing local database checks" do
    database = Runcobo::Tasks::Database.new(TaskSpec.settings(TaskSpec::PROJECT))
    staging = "postgresql://migrator:p+a%20ss@staging.example/app?sslmode=require"
    production = "postgresql://migrator@production.example/app?sslrootcert=%2Fetc%2Fdb.crt"
    env = {"STAGING_DATABASE_URL" => staging, "PRODUCTION_DATABASE_URL" => production}
    database.migration_database_url("staging", "rollback", env).should eq(staging)
    database.migration_database_url("production", "migrate", env).should eq("#{production}&sslmode=verify-full")
    database.migration_database_url("production", "rollback", env).should eq("#{production}&sslmode=verify-full")
    database.url_for("staging", env).should eq(staging)
    database.url_for("development", env).should eq(database.database_url("development", env))
    expect_raises(ArgumentError, "Unsupported local database kind") { database.database_url("staging", env) }
    expect_raises(ArgumentError, "Set STAGING_DATABASE_URL") do
      database.migration_database_url("staging", "migrate", {"DATABASE_URL" => staging})
    end

    %w(postgres:///example postgres://host postgres://host/example?host=other postgres://host/example?dbname=other
      postgres://host/example?sslmode= postgres://host/example?sslmode=require&sslmode=prefer postgres://host/example#fragment).each do |url|
      expect_raises(ArgumentError, "must specify a PostgreSQL host and database") do
        database.migration_database_url("production", "status", {"PRODUCTION_DATABASE_URL" => url})
      end
    end
  end

  it "rejects duplicate and invalid migration versions" do
    Runcobo::Tasks.temporary_directory("migration-spec-") do |root|
      path = TaskSpec.migration(root)
      database = Runcobo::Tasks::Database.new(TaskSpec.settings(root))
      File.write(path.parent / "20261120082720_duplicate.sql", "")
      expect_raises(ArgumentError, "Duplicate migration version") { Runcobo::Tasks::Migrations.new(database).files }
      File.delete(path.parent / "20261120082720_duplicate.sql")
      File.write(path.parent / "invalid.sql", "")
      expect_raises(ArgumentError, "Invalid migration name") { Runcobo::Tasks::Migrations.new(database).files }
    end
  end

  it "creates a missing PostgreSQL database through the server's maintenance database" do
    runner = TaskSpec::FakeRunner.new
    runner.handler = ->(call : TaskSpec::Call) { Runcobo::Tasks::Result.new(0, output: "") }
    database = Runcobo::Tasks::Database.new(TaskSpec.settings(TaskSpec::PROJECT), runner)
    previous = ENV.delete("TEST_DATABASE_URL")
    begin
      database.ensure_database("test").should eq("postgresql://tester@127.0.0.1:55439/sample_test")
    ensure
      ENV["TEST_DATABASE_URL"] = previous if previous
    end
    runner.calls.map(&.[:command]).should eq(%w(psql psql))
    runner.calls.each { |call| call[:args].should contain("postgresql://tester@127.0.0.1:55439/postgres") }
    runner.calls.first[:args].last.should eq("SELECT 1 FROM pg_database WHERE datname = 'sample_test'")
    runner.calls.last[:args].last.should eq(%(CREATE DATABASE "sample_test"))

    existing = TaskSpec::FakeRunner.new
    existing.handler = ->(call : TaskSpec::Call) { Runcobo::Tasks::Result.new(0, output: "1\n") }
    Runcobo::Tasks::Database.new(TaskSpec.settings(TaskSpec::PROJECT), existing).ensure_database("test")
    existing.calls.size.should eq(1)
  end

  it "defaults to a PostgreSQL server on the standard port" do
    settings = Runcobo::Tasks::Config.new(TaskSpec::PROJECT, "example", "example")
    Runcobo::Tasks::Database.new(settings).database_url("development", {} of String => String)
      .should eq("postgresql://postgres@127.0.0.1:5432/example_development")
  end

  it "runs dbmate for both directions with migration files unchanged" do
    Runcobo::Tasks.temporary_directory("migration-command-") do |root|
      path = TaskSpec.migration(root)
      original = File.read(path)
      runner = TaskSpec::FakeRunner.new
      runner.handler = ->(call : TaskSpec::Call) do
        directory = Path[call[:args][call[:args].index("--migrations-dir").not_nil! + 1]]
        File.read(directory / path.basename).should eq(original)
        Runcobo::Tasks::Result.new(0)
      end
      settings = TaskSpec.settings(root)
      database = Runcobo::Tasks::Database.new(settings, runner)
      dbmate = TaskSpec.with_dbmate_on_path(root) do
        database.migrate("test")
        database.rollback("test")
      end
      runner.calls.map { |call| call[:args][-2] }.should eq(%w(migrate rollback))
      runner.calls.each do |call|
        call[:command].should eq(dbmate)
        call[:args].should contain("--migration-lock")
        call[:args].should contain("--no-dump-schema")
        call[:args].should contain("--strict")
        call[:args].should contain("/dev/null")
        call[:env].not_nil!["DATABASE_URL"].should eq(database.database_url("test") + "?sslmode=#{ENV["PGSSLMODE"]? || "prefer"}")
        call[:env].not_nil!.has_key?("PGHOST").should be_false
      end
      File.read(path).should eq(original)
    end
  end

  it "rejects migrations without dbmate section markers" do
    Runcobo::Tasks.temporary_directory("migration-command-") do |root|
      path = TaskSpec.migration(root)
      File.write(path, "CREATE TABLE sample (id bigint);\n")
      runner = TaskSpec::FakeRunner.new
      database = Runcobo::Tasks::Database.new(TaskSpec.settings(root), runner)
      expect_raises(ArgumentError, "#{path.basename} must mark its sections with -- migrate:up and -- migrate:down") do
        database.migrate("test")
      end
      runner.calls.should be_empty
    end
  end
end

class PreparationObservingDatabase < Runcobo::Tasks::Database
  getter steps = [] of String

  def ensure_database(kind : String) : String
    steps << "ensure"
    database_url(kind)
  end

  def migrate(kind : String, options = Runcobo::Tasks::Migrations::Options.new)
    steps << "migrate"
  end
end

describe "migration preparation" do
  it "prepares by provisioning before applying migrations" do
    database = PreparationObservingDatabase.new(TaskSpec.settings(TaskSpec::PROJECT))
    database.prepare("test")
    database.steps.should eq(%w(ensure migrate))
  end

  it "writes a new migration named with the current UTC time, once" do
    Runcobo::Tasks.temporary_directory("db-new-") do |root|
      database = Runcobo::Tasks::Database.new(TaskSpec.settings(root))
      path = database.new_migration("create_posts", Time.local(2026, 12, 20, 21, 16, 5, location: Time::Location.fixed(8 * 3600)))
      path.should eq(root / "db/migrations/20261220131605_create_posts.sql")
      File.read(path).should eq("-- migrate:up\n\n\n-- migrate:down\n\n")
      expect_raises(ArgumentError, "db/migrations/20261220131605_create_posts.sql already exists") { database.new_migration("create_posts") }
      expect_raises(ArgumentError, "Migration names are lowercase letters") { database.new_migration("Create Posts") }
    end
  end
end
