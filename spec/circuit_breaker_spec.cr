require "./spec_helper"

private def fail_with(breaker)
  breaker.call { raise IO::Error.new("down") }
rescue IO::Error
end

describe Runcobo::CircuitBreaker do
  it "passes results through and opens after the configured failures in a row" do
    breaker = Runcobo::CircuitBreaker.new("payments", failures: 2, cool_down: 1.minute)
    breaker.call { 42 }.should eq(42)
    fail_with(breaker)
    breaker.state.should eq(:closed)
    fail_with(breaker)
    breaker.state.should eq(:open)

    ran = false
    error = expect_raises(Runcobo::CircuitBreaker::Open, "Circuit breaker payments is open") do
      breaker.call { ran = true }
    end
    ran.should be_false
    error.retry_after.should be > 59.seconds
  end

  it "starts counting again after a success" do
    breaker = Runcobo::CircuitBreaker.new("sms", failures: 2, cool_down: 1.minute)
    fail_with(breaker)
    breaker.call { :ok }
    fail_with(breaker)
    breaker.state.should eq(:closed)
  end

  it "lets one call through after the cool-down and closes when it succeeds" do
    breaker = Runcobo::CircuitBreaker.new("search", failures: 1, cool_down: 20.milliseconds)
    fail_with(breaker)
    sleep 30.milliseconds
    breaker.state.should eq(:half_open)
    breaker.call { :ok }.should eq(:ok)
    breaker.state.should eq(:closed)
  end

  it "opens again for another cool-down when the trial call fails" do
    breaker = Runcobo::CircuitBreaker.new("search", failures: 3, cool_down: 20.milliseconds)
    3.times { fail_with(breaker) }
    sleep 30.milliseconds
    fail_with(breaker)
    breaker.state.should eq(:open)
    expect_raises(Runcobo::CircuitBreaker::Open) { breaker.call { :ok } }
  end

  it "can be reset" do
    breaker = Runcobo::CircuitBreaker.new("mail", failures: 1, cool_down: 1.minute)
    fail_with(breaker)
    breaker.reset
    breaker.call { :ok }.should eq(:ok)
  end
end

BREAKER_SPEC = Runcobo::CircuitBreaker.new("payments", failures: 1, cool_down: 1.minute)

class CircuitBreakerSpecAction < BaseAction
  rescue_from Runcobo::CircuitBreaker::Open, with: service_unavailable

  call do
    BREAKER_SPEC.call { render_json({ok: true}) }
  end

  private def service_unavailable(error : Runcobo::CircuitBreaker::Open)
    context.response.headers["Retry-After"] = error.retry_after.total_seconds.ceil.to_i.to_s
    render_json({error: "service_unavailable"}, status_code: 503)
  end
end

describe "Runcobo::CircuitBreaker in an action" do
  it "answers an open breaker with the rescue_from handler" do
    BREAKER_SPEC.reset
    begin
      BREAKER_SPEC.call { raise IO::Error.new("down") }
    rescue IO::Error
    end
    output = IO::Memory.new
    context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/"), HTTP::Server::Response.new(output))
    CircuitBreakerSpecAction.new(context).call
    context.response.close
    response = HTTP::Client::Response.from_io(IO::Memory.new(output.to_s))
    response.status_code.should eq(503)
    response.headers["Retry-After"].should eq("60")
  end
end
