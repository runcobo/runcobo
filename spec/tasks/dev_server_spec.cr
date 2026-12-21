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

  it "fingerprints the build inputs but not volatile variables or local state" do
    Runcobo::Tasks.temporary_directory("dev-server-spec-") do |root|
      Dir.mkdir_p(root / "src")
      Dir.mkdir_p(root / "lib/shard/src")
      Dir.mkdir_p(root / "lib/shard/spec")
      Dir.mkdir_p(root / ".local/runcobo/dev")
      Dir.mkdir_p(root / "web/node_modules/pkg")
      File.write(root / "src/main.cr", "puts 1\n")
      File.write(root / "lib/shard/src/shard.cr", "")
      environment = ENV.to_h.merge({"PORT" => "3000", "PWD" => root.to_s})
      server = Runcobo::Tasks::DevServer.new(TaskSpec.settings(root), environment, IO::Memory.new)
      first = server.fingerprint.should_not be_nil

      File.write(root / ".local/runcobo/dev/server", "binary")
      File.write(root / "lib/shard/spec/shard_spec.cr", "")
      File.write(root / "web/node_modules/pkg/index.js", "")
      server.fingerprint.should eq(first)
      Runcobo::Tasks::DevServer.new(TaskSpec.settings(root), environment.merge({"PWD" => "/elsewhere"}), IO::Memory.new).fingerprint.should eq(first)
      Runcobo::Tasks::DevServer.new(TaskSpec.settings(root), environment.merge({"PORT" => "3001"}), IO::Memory.new).fingerprint.should_not eq(first)

      File.write(root / "lib/shard/shard.cr", "")
      second = server.fingerprint.should_not eq(first)
      File.write(root / "lib/shard/src/shard.cr", "# changed\n")
      third = server.fingerprint.should_not eq(second)
      File.write(root / "src/main.cr", "puts 22\n")
      server.fingerprint.should_not eq(third)
    end
  end

  it "follows symbolic links into the files they point at, once" do
    Runcobo::Tasks.temporary_directory("dev-server-spec-") do |root|
      Dir.mkdir_p(root / "app/src")
      Dir.mkdir_p(root / "shared")
      File.write(root / "app/src/main.cr", "")
      File.write(root / "shared/money.cr", "")
      File.symlink(root / "shared", root / "app/src/shared")
      File.symlink(root / "app", root / "shared/app") # A loop back to the project.
      server = Runcobo::Tasks::DevServer.new(TaskSpec.settings(root / "app"), {} of String => String, IO::Memory.new)
      first = server.fingerprint.should_not be_nil
      File.write(root / "shared/money.cr", "# changed\n")
      server.fingerprint.should_not eq(first)
    end
  end

  it "reuses the previous binary only when its fingerprint matches" do
    Runcobo::Tasks.temporary_directory("dev-server-spec-") do |root|
      Dir.mkdir_p(root / "src")
      File.write(root / "src/main.cr", "undefined_method_for_spec\n")
      output = IO::Memory.new
      server = Runcobo::Tasks::DevServer.new(TaskSpec.settings(root), ENV.to_h, output)
      Dir.mkdir_p(server.binary.parent)
      File.write(server.binary, "#!/bin/sh\nexit 0\n")
      File.chmod(server.binary, 0o755)
      File.write(server.fingerprint_path, server.fingerprint.not_nil!)

      server.restart(reuse: true).should be_true
      server.stop
      output.to_s.should contain("cobo: Nothing changed since the last build; reusing it")

      output.clear
      server.restart.should be_false
      output.to_s.should contain("cobo: Build failed")

      output.clear
      File.write(root / "src/main.cr", "also_undefined_for_spec\n")
      server.restart(reuse: true).should be_false
      output.to_s.should_not contain("reusing")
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
