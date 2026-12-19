require "./spec_helper"

private def queue_project(root : Path, engine : String) : Runcobo::Tasks::Config
  File.write(root / "runcobo.yml", "name: shop\ndatabase_prefix: shop\n")
  File.write(root / "sqlc.yaml", "version: \"2\"\nsql:\n  - engine: #{engine}\n")
  Runcobo::Tasks::Config.load(root)
end

private def shard_migrations(root : Path, engine : String, names : Array(String)) : Nil
  source = root / "lib/slate/src/slate/sql" / engine
  Dir.mkdir_p(source)
  names.each { |name| File.write(source / name, "-- #{name}\n") }
end

describe Runcobo::Tasks::QueueSetup do
  {% for engine in %w(postgresql mysql sqlite) %}
    it "copies the {{engine.id}} migrations of the installed shard once" do
      Runcobo::Tasks.temporary_directory("queue-setup-") do |root|
        config = queue_project(root, {{engine}})
        shard_migrations(root, {{engine}}, %w(2_add_b.sql 1_create_a.sql 10_add_c.sql))
        output = IO::Memory.new
        Runcobo::Tasks::QueueSetup.new(config, output, Time.local(2026, 12, 18, 9, 30, 5)).run
        File.read(root / "db/migrations/20261218093005_create_a.sql").should eq("-- 1_create_a.sql\n")
        File.read(root / "db/migrations/20261218093006_add_b.sql").should eq("-- 2_add_b.sql\n")
        File.read(root / "db/migrations/20261218093007_add_c.sql").should eq("-- 10_add_c.sql\n")
        worker = File.read(root / "src/worker.cr")
        worker.should contain("Shop::Store.open(ENV[\"DATABASE_URL\"]) do |store|")
        worker.should contain("Slate::Admin.new(store).run(ARGV)")
        worker.should contain("worker: Shop::Worker.new(store)")
        worker.includes?("listen_url").should eq({{engine == "postgresql"}})
        job = File.read(root / "src/jobs/job.cr")
        job.should contain("abstract class Shop::Job < Slate::Job")
        job.should contain("getter! store : Shop::Store::Queries")
        job.should contain("job.is_a?(Shop::Job) ? job.inject(@store) : job")
        output.to_s.should contain("subclasses of Shop::Job")

        output = IO::Memory.new
        Runcobo::Tasks::QueueSetup.new(config, output, Time.local(2026, 12, 19)).run
        output.to_s.should contain("  skip    db/migrations/20261218093005_create_a.sql (exists)")
        output.to_s.should contain("  skip    src/worker.cr (exists)")
        output.to_s.should contain("  skip    src/jobs/job.cr (exists)")
        Dir.children(root / "db/migrations").size.should eq(3)
      end
    end
  {% end %}

  it "adds the migrations of a newer shard" do
    Runcobo::Tasks.temporary_directory("queue-setup-") do |root|
      config = queue_project(root, "mysql")
      Dir.mkdir_p(root / "db/migrations")
      File.write(root / "db/migrations/20261218093005_create_a.sql", "-- released\n")
      shard_migrations(root, "mysql", %w(1_create_a.sql 2_add_b.sql))
      Runcobo::Tasks::QueueSetup.new(config, IO::Memory.new, Time.local(2026, 12, 19, 10, 0, 0)).run
      File.read(root / "db/migrations/20261218093005_create_a.sql").should eq("-- released\n")
      File.read(root / "db/migrations/20261219100000_add_b.sql").should eq("-- 2_add_b.sql\n")
    end
  end

  it "asks for the shard when it is not installed" do
    Runcobo::Tasks.temporary_directory("queue-setup-") do |root|
      queue_project(root, "sqlite")
      expect_raises(ArgumentError, "Add the slate shard first") do
        Runcobo::Tasks::Command.run(["add", "queue"], root)
      end
      expect_raises(ArgumentError, "Usage: cobo add") do
        Runcobo::Tasks::Command.run(["add", "queue", "--upgrade"], root)
      end
    end
  end
end
