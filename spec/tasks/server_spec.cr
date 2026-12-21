require "./spec_helper"

describe Runcobo::Tasks::Runner do
  it "preserves child exit codes and diagnostics without invoking a shell" do
    result = Runcobo::Tasks::Runner.new.run("sh", ["-c", "printf failure >&2; exit 7"], capture: true, check: false)
    result.exit_code.should eq(7)
    result.error.should eq("failure")
    error = expect_raises(Runcobo::Tasks::CommandError) { Runcobo::Tasks::Runner.new.run("sh", ["-c", "exit 7"], capture: true) }
    error.exit_code.should eq(7)
  end
end

private class SetupSpecDatabase < Runcobo::Tasks::Database
  property created = false
  property migration_error : Exception? = nil

  def create_database(kind : String) : Bool
    created
  end

  def migrate(kind : String, options = Runcobo::Tasks::Migrations::Options.new)
    migration_error.try { |error| raise error }
  end
end

describe Runcobo::Tasks::Server do
  it "seeds the development database only when cobo dev created it" do
    Runcobo::Tasks.temporary_directory("development-spec-") do |root|
      FileUtils.cp(TaskSpec::PROJECT / "sqlc.yaml", root / "sqlc.yaml")
      settings = Runcobo::Tasks::Config.new(root, "sample", "sample", "sample", 55888, seed_command: %w(crystal run src/seed.cr))
      runner = TaskSpec::FakeRunner.new
      database = SetupSpecDatabase.new(settings, runner)
      server = Runcobo::Tasks::Server.new(database)

      server.setup({} of String => String)
      runner.calls.should be_empty

      database.created = true
      server.setup({"RUNCOBO_ENV" => "development", "SESSION_SECRET" => "dev"})
      runner.calls.size.should eq(1)
      runner.calls.first[:command].should eq("crystal")
      runner.calls.first[:args].should eq(%w(run src/seed.cr))
      runner.calls.first[:env].not_nil!["RUNCOBO_ENV"].should eq("development")
      runner.calls.first[:env].not_nil!["SESSION_SECRET"].should eq("dev")
      runner.calls.first[:env].not_nil!["DATABASE_URL"].should eq(database.database_url("development"))
    end
  end

  it "says how to load the seeds when the run that created the database fails" do
    Runcobo::Tasks.temporary_directory("development-spec-") do |root|
      FileUtils.cp(TaskSpec::PROJECT / "sqlc.yaml", root / "sqlc.yaml")
      settings = Runcobo::Tasks::Config.new(root, "sample", "sample", "sample", 55888, seed_command: %w(crystal run src/seed.cr))
      runner = TaskSpec::FakeRunner.new
      runner.handler = ->(call : TaskSpec::Call) { raise Runcobo::Tasks::CommandError.new(call[:command], 1, "seed.cr: syntax error") }
      database = SetupSpecDatabase.new(settings, runner)
      database.created = true
      error = expect_raises(Runcobo::Tasks::SeedsNotLoaded) { database.prepare("development") }
      error.message.not_nil!.should contain("syntax error")
      error.message.not_nil!.should contain("run bin/cobo db seed")

      database.migration_error = Exception.new("migration failed")
      expect_raises(Runcobo::Tasks::SeedsNotLoaded, /migration failed/) { database.prepare("development") }
      database.created = false
      plain = expect_raises(Exception, "migration failed") { database.prepare("development") }
      plain.should_not be_a(Runcobo::Tasks::SeedsNotLoaded)

      database.migration_error = nil
      database.created = true
      runner.calls.clear
      database.prepare("test").should be_true
      runner.calls.should be_empty
    end
  end

  it "creates a private local secret once and honors inherited development settings" do
    Runcobo::Tasks.temporary_directory("development-spec-") do |root|
      database = Runcobo::Tasks::Database.new(TaskSpec.settings(root))
      development = Runcobo::Tasks::Server.new(database)
      inherited = {"HOST" => "127.0.0.1", "PORT" => "3999", "PUBLIC_BASE_URL" => "https://example.test"}
      first = development.environment(inherited)
      secret = root / ".local/development-secret"
      first["JWT_SECRET"].should eq(File.read(secret))
      File.info(secret).permissions.value.should eq(0o600)
      development.environment(inherited)["JWT_SECRET"].should eq(first["JWT_SECRET"])
      first["PORT"].should eq("3999")
      first["PUBLIC_BASE_URL"].should eq("https://example.test")
      first["DATABASE_URL"].should eq(database.database_url("development"))
      first["RUNCOBO_ENV"].should eq("development")
      development.environment({"RUNCOBO_ENV" => "production"})["RUNCOBO_ENV"].should eq("development")
      inherited.has_key?("JWT_SECRET").should be_false
    end
  end

  it "can be reused by an application without JWT secrets, seed commands or a database" do
    Runcobo::Tasks.temporary_directory("development-spec-") do |root|
      settings = Runcobo::Tasks::Config.new(root, "sample", "sample", "sample", 55888)
      runner = TaskSpec::FakeRunner.new
      database = Runcobo::Tasks::Database.new(settings, runner)
      Runcobo::Tasks::Server.new(database).environment({} of String => String).should eq({"RUNCOBO_ENV" => "development"})
      FileUtils.cp(TaskSpec::PROJECT / "sqlc.yaml", root / "sqlc.yaml")
      database = Runcobo::Tasks::Database.new(Runcobo::Tasks::Config.new(root, "sample", "sample", "sample", 55888), runner)
      environment = Runcobo::Tasks::Server.new(database).environment({} of String => String)
      environment.keys.sort.should eq(["DATABASE_URL", "RUNCOBO_ENV"])
      File.exists?(root / ".local/development-secret").should be_false
      database.seed("development")
      runner.calls.should be_empty
    end
  end
end

it "can compile database tooling without loading application or command code" do
  Runcobo::Tasks::Runner.new.run("crystal", ["build", "--no-codegen", (TaskSpec::ROOT / "spec/tasks/fixtures/database_import.cr").to_s], capture: true)
end

it "does not import development tasks through the framework runtime" do
  Runcobo::Tasks::Runner.new.run("crystal", ["build", "--no-codegen", (TaskSpec::ROOT / "spec/tasks/fixtures/runtime_import.cr").to_s], capture: true)
end
