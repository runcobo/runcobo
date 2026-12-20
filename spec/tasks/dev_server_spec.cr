require "./spec_helper"

describe Runcobo::Tasks::Watcher do
  it "reports added, modified and removed sources but not other files" do
    Runcobo::Tasks.temporary_directory("watcher-spec-") do |root|
      Dir.mkdir_p(root / "src/actions/posts")
      Dir.mkdir_p(root / "public")
      File.write(root / "src/main.cr", "")
      File.write(root / "src/actions/posts/show_post.jbuilder", "")
      watcher = Runcobo::Tasks::Watcher.new(root)
      watcher.changes.should be_empty

      File.touch(root / "src/main.cr", Time.utc + 1.second)
      File.write(root / "src/actions/posts/show_post.water", "")
      File.write(root / "shard.lock", "")
      File.write(root / "public/app.css", "")
      File.write(root / "src/notes.txt", "")
      watcher.changes.should eq(%w(shard.lock src/actions/posts/show_post.water src/main.cr))
      watcher.changes.should be_empty

      File.delete(root / "src/actions/posts/show_post.jbuilder")
      watcher.changes.should eq(%w(src/actions/posts/show_post.jbuilder))
    end
  end

  it "reports ECR templates and translation files" do
    Runcobo::Tasks.temporary_directory("watcher-spec-") do |root|
      Dir.mkdir_p(root / "src/actions/home")
      Dir.mkdir_p(root / "config/locales")
      watcher = Runcobo::Tasks::Watcher.new(root)
      File.write(root / "src/actions/home/show_home.ecr", "")
      File.write(root / "config/locales/app.en.yml", "")
      watcher.changes.should eq(%w(config/locales/app.en.yml src/actions/home/show_home.ecr))
    end
  end

  it "watches configuration files separately" do
    Runcobo::Tasks.temporary_directory("watcher-spec-") do |root|
      watcher = Runcobo::Tasks::Watcher.new(root, Runcobo::Tasks::Watcher::CONFIGS)
      File.write(root / "runcobo.yml", "")
      File.write(root / "sqlc.yaml", "")
      watcher.changes.should eq(%w(runcobo.yml sqlc.yaml))
    end
  end
end

describe Runcobo::Tasks::DevServer do
  it "requires src/main.cr" do
    Runcobo::Tasks.temporary_directory("dev-server-spec-") do |root|
      server = Runcobo::Tasks::DevServer.new(TaskSpec.settings(root), {} of String => String, IO::Memory.new)
      expect_raises(ArgumentError, "cobo dev builds src/main.cr, which was not found") { server.run }
    end
  end

  it "keeps no previous binary when a build fails" do
    Runcobo::Tasks.temporary_directory("dev-server-spec-") do |root|
      Dir.mkdir_p(root / "src")
      File.write(root / "src/main.cr", "undefined_method_for_spec\n")
      output = IO::Memory.new
      server = Runcobo::Tasks::DevServer.new(TaskSpec.settings(root), ENV.to_h, output)
      Dir.mkdir_p(server.binary.parent)
      server.restart.should be_false
      output.to_s.should contain("cobo: Build failed; waiting for changes")
      Dir.children(server.binary.parent).should be_empty
    end
  end
end
