require "./spec_helper"

describe "view configuration diagnostics" do
  it "rejects missing template" do
    output = IO::Memory.new
    result = Process.run("crystal", ["build", "--no-codegen", "--no-color", "spec/fixtures/render/missing_template.cr"], output: output, error: output)
    result.success?.should be_false
    output.to_s.should contain("Template not found: spec/fixtures/views/not_present.jbuilder")
  end

  it "rejects missing layout" do
    output = IO::Memory.new
    result = Process.run("crystal", ["build", "--no-codegen", "--no-color", "spec/fixtures/render/missing_layout.cr"], output: output, error: output)
    result.success?.should be_false
    output.to_s.should contain("Layout not found: spec/fixtures/layouts/not_present.jbuilder")
  end

  it "rejects unknown engine" do
    output = IO::Memory.new
    result = Process.run("crystal", ["build", "--no-codegen", "--no-color", "spec/fixtures/render/unknown_engine.cr"], output: output, error: output)
    result.success?.should be_false
    output.to_s.should contain("View engine must be :jbuilder, :water or :ecr")
  end

  it "rejects dynamic template" do
    output = IO::Memory.new
    result = Process.run("crystal", ["build", "--no-codegen", "--no-color", "spec/fixtures/render/dynamic_template.cr"], output: output, error: output)
    result.success?.should be_false
    output.to_s.should contain("Template names must be string or symbol literals")
  end

  it "rejects repeated config" do
    output = IO::Memory.new
    result = Process.run("crystal", ["build", "--no-codegen", "--no-color", "spec/fixtures/render/repeated_config.cr"], output: output, error: output)
    result.success?.should be_false
    output.to_s.should contain("Runcobo.views may only be configured once")
  end

  it "selects Water as the configured default engine" do
    output = IO::Memory.new
    result = Process.run("crystal", ["run", "--no-color", "spec/fixtures/render/water_default.cr"], output: output, error: output)
    result.success?.should be_true, output.to_s
    output.to_s.should eq("text/html\n<span>default water</span>\n")
  end

  it "renders templates, partials and layouts from src/views without configuration" do
    output = run_default_views_fixture("src/main.cr")
    output.should eq(%({"id":1,"title":"Hello"}\n{"data":{"id":1,"title":"Hello"}}\n))
  end

  it "lets Runcobo.views replace the default root" do
    run_default_views_fixture("src/custom.cr").should eq(%({"custom":true}\n))
  end

  {"water", "ecr"}.each do |engine|
    it "renders Jbuilder partials when the default engine is #{engine}" do
      run_default_views_fixture("src/#{engine}.cr").should eq(%({"id":1,"title":"Hello"}\n))
    end
  end

  it "keeps the Jbuilder templates an application registered itself" do
    run_default_views_fixture("src/own_templates.cr").should eq(%({"id":1,"title":"Hello"}\n))
  end
end

# The fixture is compiled from its own directory, as an application would be.
private def run_default_views_fixture(entry : String) : String
  root = File.join(__DIR__, "fixtures/default_views")
  output = IO::Memory.new
  env_path = IO::Memory.new
  Process.run("crystal", ["env", "CRYSTAL_PATH"], output: env_path)
  result = Process.run("crystal", ["run", "--no-color", entry], output: output, error: output, chdir: root,
    env: {"CRYSTAL_PATH" => "#{File.expand_path("../lib", __DIR__)}:#{env_path.to_s.strip}"})
  result.success?.should be_true, output.to_s
  output.to_s
end
