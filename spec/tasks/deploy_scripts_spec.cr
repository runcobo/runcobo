require "./spec_helper"

module DeployScriptsSpec
  def self.project(root : Path)
    File.write(root / "shard.yml", "name: blog\nversion: 0.1.0\n")
  end

  def self.run(root : Path, mode = "binary") : String
    output = IO::Memory.new
    Runcobo::Tasks::DeployScripts.new(root, mode, output).run
    output.to_s
  end
end

describe Runcobo::Tasks::DeployScripts do
  it "writes systemd deploy scripts for binary mode" do
    Runcobo::Tasks.temporary_directory("deploy-spec-") do |root|
      DeployScriptsSpec.project(root)
      output = DeployScriptsSpec.run(root)

      %w(config.sh setup.sh deploy.sh rollback.sh server.sh nginx.conf blog@.service blog-worker@.service).each do |file|
        File.exists?(root / "deploy" / file).should be_true, file
        output.should contain("  create  deploy/#{file}")
      end
      File.exists?(root / "deploy/Dockerfile").should be_false
      %w(setup.sh deploy.sh rollback.sh server.sh).each do |script|
        (File.info(root / "deploy" / script).permissions.value & 0o111).should_not eq(0), script
      end

      config = File.read(root / "deploy/config.sh")
      config.should contain("APP=blog ")
      config.should contain("APP_DIR=/opt/blog ")
      config.should contain("MODE=binary\n")
      File.read(root / "deploy/nginx.conf").should contain("upstream blog {")
      File.read(root / "deploy/blog@.service").should contain("ExecStart=@APP_DIR@/current/bin/web")
      %w(blog@.service blog-worker@.service).each do |unit|
        File.read(root / "deploy" / unit).should contain("Environment=RUNCOBO_ENV=production\nEnvironmentFile=@APP_DIR@/shared/production.env\n")
      end

      setup = File.read(root / "deploy/setup.sh")
      setup.should match(/^DBMATE_VERSION=\d+\.\d+\.\d+$/m)
      setup.should match(/^DBMATE_SHA256_AMD64=[0-9a-f]{64}$/m)
      setup.should match(/^DBMATE_SHA256_ARM64=[0-9a-f]{64}$/m)
      Runcobo::Tasks::DeployScripts::TEMPLATES.keys.each do |template|
        File.exists?(root / "deploy" / template) && File.read(root / "deploy" / template).should_not contain("{{")
      end
      output.should contain("deploy/setup.sh")
    end
  end

  it "writes a Dockerfile instead of services for docker mode" do
    Runcobo::Tasks.temporary_directory("deploy-spec-") do |root|
      DeployScriptsSpec.project(root)
      DeployScriptsSpec.run(root, "docker")

      File.read(root / "deploy/config.sh").should contain("MODE=docker\n")
      dockerfile = File.read(root / "deploy/Dockerfile")
      dockerfile.should match(/amd64\) digest=[0-9a-f]{64}/)
      dockerfile.should_not contain("{{")
      dockerfile.should contain("ENV RUNCOBO_ENV=production\n")
      File.exists?(root / "deploy/blog@.service").should be_false
    end
  end

  it "keeps existing files when run again" do
    Runcobo::Tasks.temporary_directory("deploy-spec-") do |root|
      DeployScriptsSpec.project(root)
      DeployScriptsSpec.run(root)
      File.write(root / "deploy/config.sh", "SERVER=edited\n")

      output = DeployScriptsSpec.run(root, "docker")
      output.should contain("  skip    deploy/config.sh (exists)")
      output.should contain("  create  deploy/Dockerfile")
      File.read(root / "deploy/config.sh").should eq("SERVER=edited\n")
    end
  end

  it "rejects unknown modes and directories without a shard" do
    Runcobo::Tasks.temporary_directory("deploy-spec-") do |root|
      expect_raises(ArgumentError, "shard.yml not found") { Runcobo::Tasks::DeployScripts.new(root) }
      DeployScriptsSpec.project(root)
      expect_raises(ArgumentError, "Deploy mode must be one of") { Runcobo::Tasks::DeployScripts.new(root, "kubernetes") }
    end
  end
end
