require "./spec_helper"

describe Runcobo::Tasks::Config do
  it "loads project differences while preserving native migration and crsql defaults" do
    Runcobo::Tasks.temporary_directory("task-config-") do |root|
      File.write(root / "runcobo.yml", <<-YAML)
        name: example
        database_prefix: example
        database_user: tester
        database_port: 55678
        seed_command: [crystal, run, src/seed.cr]
        development_environment:
          PORT: "3456"
        YAML
      config = Runcobo::Tasks::Config.load(root)
      config.root.should eq(root)
      config.migration_directory.should eq("db/migrations")
      config.generator_config.should eq("sqlc.yaml")
      config.seed_command.should eq(["crystal", "run", "src/seed.cr"])
      config.development_environment["PORT"].should eq("3456")
      config.secret_environment.should be_nil
      original = File.read(root / "runcobo.yml")
      File.write(root / "runcobo.yml", original + "\nserver_command: [crystal, run, src/main.cr]\n")
      expect_raises(YAML::ParseException, "Unknown yaml attribute: server_command") { Runcobo::Tasks::Config.load(root) }
      File.write(root / "runcobo.yml", original + "\ndatabase_prt: 1234\n")
      expect_raises(YAML::ParseException, "Unknown yaml attribute: database_prt") { Runcobo::Tasks::Config.load(root) }
    end
  end
end

describe Runcobo::Tasks::Command do
  it "shows database help without reading a project configuration" do
    runner = Runcobo::Tasks::Runner.new
    Runcobo::Tasks.temporary_directory("task-command-") do |root|
      executable = (TaskSpec::ROOT / "bin/cobo").to_s
      help = runner.run(executable, ["db", "--help"], chdir: root, capture: true).output
      %w(ensure prepare migrate status rollback wait seed console verify snapshot).each do |operation|
        help.should match(/^\s{2}#{operation}\b/m)
      end
      help.should contain("ENV defaults to development")
      help.should contain("migrate, rollback, status, wait, seed and console also accept staging and production")
      help.should contain("prepare [ENV]     Run ensure, then apply pending migrations; seed a development database it created")
      help.should contain("run seed to load seed data again")
      help.should contain("migrate [ENV]     Apply pending migrations to an existing database")
      Dir.children(root).should be_empty
    end
  end

  it "rejects invalid operations, kinds and trailing arguments before loading configuration or creating state" do
    Runcobo::Tasks.temporary_directory("task-command-") do |root|
      [["db", "start"], ["db", "stop"], ["db", "prepare", "staging"], ["db", "ensure", "production"], ["db", "seed", "nowhere"], ["task", "run"], ["console", "test"], ["db", "unknown"], ["db", "snapshot", "development"],
       ["db", "migrate", "staging", "20261125001234"], ["db", "migrate", "staging", "--url", "ignored"], ["db", "wait", "--wait-timeout"],
       ["generate", "--bad"], ["dev", "extra"], ["crsql-build", "extra"], ["unknown"]].each do |args|
        error = expect_raises(ArgumentError) { Runcobo::Tasks::Command.run(args, root) }
        error.message.not_nil!.should_not contain("runcobo.yml")
      end
      Dir.children(root).should be_empty
    end
  end

  it "provides help and version without project configuration and returns failure for unknown commands" do
    runner = Runcobo::Tasks::Runner.new
    Runcobo::Tasks.temporary_directory("task-command-") do |root|
      executable = (TaskSpec::ROOT / "bin/cobo").to_s
      help = runner.run(executable, ["--help"], chdir: root, capture: true).output
      help.should contain("Usage: cobo ")
      help.should contain("db snapshot")
      help.should contain("runcobo.yml")
      runner.run(executable, ["--version"], chdir: root, capture: true).output.should contain("Runcobo")
      runner.run(executable, ["db", "migrate", "--help"], chdir: root, capture: true).output.should contain("--migration-lock-timeout")
      runner.run(executable, ["unknown"], chdir: root, capture: true, check: false).exit_code.should eq(1)
      Dir.children(root).should be_empty
    end
  end
end
