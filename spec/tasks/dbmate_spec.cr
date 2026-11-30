require "./spec_helper"

describe Runcobo::Tasks::Dbmate do
  it "uses dbmate from the search path without downloading" do
    Runcobo::Tasks.temporary_directory("dbmate-path-") do |root|
      runner = TaskSpec::FakeRunner.new
      expected = TaskSpec.with_dbmate_on_path(root) do
        Runcobo::Tasks::Dbmate.new(root, runner, ENV["PATH"]?).executable.should eq((root / "fake-bin/dbmate").to_s)
      end
      expected.should eq((root / "fake-bin/dbmate").to_s)
      runner.calls.should be_empty
      Dir.exists?(root / ".local").should be_false
    end
  end

  it "installs the pinned release into the project on first use" do
    Runcobo::Tasks.temporary_directory("dbmate-install-") do |root|
      empty = root / "empty-bin"
      Dir.mkdir_p(empty)
      runner = TaskSpec::FakeRunner.new
      installer = ""
      runner.handler = ->(call : TaskSpec::Call) do
        installer = File.read(call[:args][0])
        Runcobo::Tasks::Result.new(0)
      end
      dbmate = Runcobo::Tasks::Dbmate.new(root, runner, empty.to_s)
      dbmate.executable.should eq((root / ".local/runcobo/dbmate/dbmate").to_s)
      runner.calls.size.should eq(1)
      runner.calls.first[:command].should eq("sh")
      runner.calls.first[:args][1].should eq(dbmate.cached.to_s)
      installer.should eq(File.read(TaskSpec::ROOT / "scripts/install-dbmate.sh"))
      File.exists?(runner.calls.first[:args][0]).should be_false
    end
  end

  it "reports installer failures" do
    Runcobo::Tasks.temporary_directory("dbmate-failure-") do |root|
      empty = root / "empty-bin"
      Dir.mkdir_p(empty)
      runner = TaskSpec::FakeRunner.new
      runner.handler = ->(_call : TaskSpec::Call) { Runcobo::Tasks::Result.new(1, error: "Downloading dbmate requires curl.") }
      expect_raises(Runcobo::Tasks::CommandError, "Downloading dbmate requires curl.") do
        Runcobo::Tasks::Dbmate.new(root, runner, empty.to_s).executable
      end
    end
  end
end
