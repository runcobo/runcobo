require "./spec_helper"

private def compile_validation_fixture(name : String)
  diagnostics = IO::Memory.new
  status = Process.run("crystal", ["build", "--no-codegen", "--no-color", File.join(__DIR__, "fixtures", "validation", name)],
    output: diagnostics, error: diagnostics)
  {status, diagnostics.to_s}
end

describe "compile-time checks" do
  it "gives validate a concrete output type" do
    status, diagnostics = compile_validation_fixture("correct_output_types.cr")
    status.success?.should be_true, diagnostics
  end

  {
    "wrong_output_type.cr"           => "not Int64",
    "optional_output_type.cr"        => "not (String | Nil)",
    "unknown_skipped_filter.cr"      => "skip authenticate: no such filter is declared on FixtureAction",
    "rescue_from_exception.cr"       => "rescue_from Exception would hide every error from Runcobo::ErrorHandler",
    "rescue_from_without_handler.cr" => "rescue_from needs a handler",
    "rescue_from_non_exception.cr"   => "rescue_from Reference: Reference is not a subclass of Exception",
  }.each do |fixture, message|
    it "rejects #{fixture}" do
      status, diagnostics = compile_validation_fixture(fixture)
      status.success?.should be_false
      diagnostics.should contain(message)
    end
  end
end
