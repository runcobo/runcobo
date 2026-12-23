require "./spec_helper"

module InitSpec
  # The files `crystal init app NAME` writes, plus the runcobo dependency a developer adds.
  def self.crystal_project(root : Path, name = "blog")
    Dir.mkdir_p(root / "src")
    Dir.mkdir_p(root / "spec")
    File.write(root / "shard.yml", <<-YAML)
      name: #{name}
      version: 0.1.0

      targets:
        #{name}:
          main: src/#{name}.cr

      crystal: '>= 1.22.3'

      license: MIT

      dependencies:
        runcobo:
          github: runcobo/runcobo

      YAML
    File.write(root / "src/#{name}.cr", "module Blog\n  VERSION = \"0.1.0\"\n\n  # TODO: Put your code here\nend\n")
    File.write(root / "spec/spec_helper.cr", %(require "spec"\nrequire "../src/#{name}"\n))
    File.write(root / "spec/#{name}_spec.cr", %(require "./spec_helper"\n\ndescribe Blog do\n  it "works" do\n    false.should eq(true)\n  end\nend\n))
    File.write(root / ".gitignore", "/lib/\n/bin/\n")
  end

  def self.run(root : Path, database : String) : {TaskSpec::FakeRunner, String}
    runner = TaskSpec::FakeRunner.new
    output = IO::Memory.new
    Runcobo::Tasks::ProjectInit.new(root, database, runner, output).run
    {runner, output.to_s}
  end
end

describe Runcobo::Tasks::ProjectInit do
  it "turns a crystal init project into a Runcobo application" do
    Runcobo::Tasks.temporary_directory("init-spec-") do |root|
      InitSpec.crystal_project(root)
      runner, output = InitSpec.run(root, "postgresql")

      File.exists?(root / "src/blog.cr").should be_false
      File.exists?(root / "spec/blog_spec.cr").should be_false
      output.should contain("  remove  src/blog.cr")
      %w(runcobo.yml sqlc.yaml src/app.cr src/main.cr src/actions/base_action.cr src/contracts/.gitkeep src/views/.gitkeep src/web/handlers.cr
        spec/spec_helper.cr spec/store_spec.cr
        db/migrations/.gitkeep db/queries/health.sql public/.gitkeep AGENTS.md
        config/locales/app.en.yml config/locales/rosetta.en.yml).each do |path|
        File.exists?(root / path).should be_true, path
      end
      Runcobo::Tasks::Config.load(root).engine.should eq(Runcobo::Tasks::Engine::Postgresql)
      Dir.exists?(root / "src/actions/home").should be_false
      File.read(root / "spec/store_spec.cr").should contain("TEST_STORE.ping")
      helper = File.read(root / "spec/spec_helper.cr")
      helper.should contain(%(ENV["RUNCOBO_ENV"] ||= "test"\nrequire "../src/app"))
      File.read(root / "src/actions/base_action.cr").should contain("context.blog_store")
      File.read(root / "src/app.cr").should contain(%(require "pg"))
      File.read(root / "src/app.cr").should contain(%(require "./persistence/generated/queries"\n\nRuncobo.i18n(default: :en)\n\nrequire "./actions/base_action"))
      File.read(root / "config/locales/rosetta.en.yml").should contain("MIT License, Copyright (c) 2022 Wout")
      File.read(root / "AGENTS.md").should contain(%(I18n.t("posts.title")))
      File.read(root / "AGENTS.md").should contain("validate(ShowPostContract)")

      shard = File.read(root / "shard.yml")
      shard.should contain("main: src/main.cr")
      shard.should end_with("  runcobo:\n    github: runcobo/runcobo\n  pg:\n    github: will/crystal-pg\n    version: ~> 0.31.0\n")
      File.read(root / ".gitignore").should eq("/lib/\n/bin/\n/.local/\n")

      runner.calls.first[:command].should eq("shards")
      runner.calls.first[:args].should eq(["install"])
      output.should contain("bin/cobo test --prepare")
    end
  end

  it "leaves out the database for --database none" do
    Runcobo::Tasks.temporary_directory("init-spec-") do |root|
      InitSpec.crystal_project(root)
      runner, _ = InitSpec.run(root, "none")

      %w(sqlc.yaml src/web/handlers.cr db).each { |path| File.exists?(root / path).should be_false, path }
      File.read(root / "src/main.cr").should eq(%(require "./app"\n\nRuncobo.start\n))
      File.read(root / "src/app.cr").should eq(%(require "runcobo"\n\nRuncobo.i18n(default: :en)\n\nrequire "./actions/base_action"\nrequire "./actions/**"\nrequire "./contracts/**"\n))
      File.exists?(root / "config/locales/app.en.yml").should be_true
      File.exists?(root / "spec/store_spec.cr").should be_false
      File.read(root / "shard.yml").should_not contain("crystal-pg")
      Runcobo::Tasks::Config.load(root).engine?.should be_nil
      runner.calls.map(&.[:command]).should eq(["shards"])
      File.exists?(root / "AGENTS.md").should be_true
    end
  end

  it "keeps an existing AGENTS.md" do
    Runcobo::Tasks.temporary_directory("init-spec-") do |root|
      InitSpec.crystal_project(root)
      File.write(root / "AGENTS.md", "# Our rules\n")
      _, output = InitSpec.run(root, "none")
      File.read(root / "AGENTS.md").should eq("# Our rules\n")
      output.should contain("  skip    AGENTS.md (exists)")
    end
  end

  it "derives Crystal and database names from a hyphenated project name" do
    Runcobo::Tasks.temporary_directory("init-spec-") do |root|
      InitSpec.crystal_project(root, "my-app")
      InitSpec.run(root, "sqlite")
      File.read(root / "runcobo.yml").should start_with("name: my-app\ndatabase_prefix: my_app")
      File.read(root / "runcobo.yml").should contain("secret_environment: SESSION_SECRET")
      File.read(root / "src/web/handlers.cr").should contain("property! my_app_store : MyApp::Store::Queries")
      File.read(root / "sqlc.yaml").should contain("engine: sqlite")
    end
  end

  it "refuses to overwrite files and changes nothing" do
    Runcobo::Tasks.temporary_directory("init-spec-") do |root|
      InitSpec.crystal_project(root)
      File.write(root / "spec/spec_helper.cr", "# my own helper\n")
      Dir.mkdir_p(root / "src/actions")
      File.write(root / "src/actions/base_action.cr", "# mine\n")
      before = TaskSpec.snapshot(root)
      error = expect_raises(ArgumentError) { InitSpec.run(root, "postgresql") }
      error.message.should eq("cobo init would overwrite existing files: src/actions/base_action.cr, spec/spec_helper.cr")
      TaskSpec.snapshot(root).should eq(before)
    end
  end

  it "keeps crystal init files the developer has changed" do
    Runcobo::Tasks.temporary_directory("init-spec-") do |root|
      InitSpec.crystal_project(root)
      File.write(root / "src/blog.cr", "module Blog\n  def self.greet\n  end\nend\n")
      InitSpec.run(root, "none")
      File.read(root / "src/blog.cr").should contain("greet")
    end
  end

  it "validates its arguments before writing anything" do
    Runcobo::Tasks.temporary_directory("init-spec-") do |root|
      expect_raises(ArgumentError, "shard.yml not found") { InitSpec.run(root, "postgresql") }
      InitSpec.crystal_project(root)
      expect_raises(ArgumentError, "--database must be one of: postgresql, mysql, sqlite, none") { InitSpec.run(root, "oracle") }
      File.exists?(root / "runcobo.yml").should be_false
    end
  end
end

describe "migrations in a new project" do
  it "reports an empty migrations directory instead of running dbmate" do
    Runcobo::Tasks.temporary_directory("init-spec-") do |root|
      Dir.mkdir_p(root / "db/migrations")
      runner = TaskSpec::FakeRunner.new
      output = IO::Memory.new
      database = Runcobo::Tasks::Database.new(TaskSpec.settings(root), runner)
      migrations = Runcobo::Tasks::Migrations.new(database, output)
      migrations.run(database.database_url("test", {} of String => String), "migrate")
      migrations.status(database.database_url("test", {} of String => String))
      runner.calls.should be_empty
      output.to_s.should eq("No migrations in db/migrations.\nNo migrations in db/migrations.\n")
    end
  end
end
