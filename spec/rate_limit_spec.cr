require "./spec_helper"

class RateLimitSpecAction < BaseAction
  rate_limit to: 2, within: 1.minute
  rate_limit to: 1, within: 1.minute, by: request.headers["X-Api-Key"]?, name: "api_key"

  call do
    render_plain "ok"
  end
end

abstract class RateLimitSpecBase < BaseAction
  rate_limit to: 1, within: 1.minute
end

class RateLimitSpecFirst < RateLimitSpecBase
  call do
    render_plain "first"
  end
end

class RateLimitSpecSecond < RateLimitSpecBase
  call do
    render_plain "second"
  end

  protected def rate_limited(retry_after : Time::Span)
    render_json({error: "slow down"}, status_code: 429)
  end
end

private def limited_request(action_class, headers = HTTP::Headers.new) : HTTP::Client::Response
  output = IO::Memory.new
  context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/", headers), HTTP::Server::Response.new(output))
  action_class.new(context).call
  context.response.close
  HTTP::Client::Response.from_io(IO::Memory.new(output.to_s))
end

describe "rate_limit" do
  before_each { Runcobo::RateLimit.reset }

  it "answers 429 with Retry-After once a client is over the limit" do
    headers = HTTP::Headers{"X-Api-Key" => "a"}
    limited_request(RateLimitSpecAction, headers).status_code.should eq(200)
    over = limited_request(RateLimitSpecAction, headers)
    over.status_code.should eq(429)
    over.body.should eq("Too Many Requests")
    over.headers["Retry-After"].to_i.should be_close(60, 1)
  end

  it "counts each limit by its own key" do
    limited_request(RateLimitSpecAction, HTTP::Headers{"X-Api-Key" => "a"}).status_code.should eq(200)
    limited_request(RateLimitSpecAction, HTTP::Headers{"X-Api-Key" => "b"}).status_code.should eq(200)
    # Both requests came from the same (unknown) address, so the default limit of 2 is now used up.
    limited_request(RateLimitSpecAction, HTTP::Headers{"X-Api-Key" => "c"}).status_code.should eq(429)
  end

  it "applies an inherited limit to each action separately and lets it change the response" do
    limited_request(RateLimitSpecFirst).body.should eq("first")
    limited_request(RateLimitSpecFirst).status_code.should eq(429)
    limited_request(RateLimitSpecSecond).body.should eq("second")
    over = limited_request(RateLimitSpecSecond)
    over.status_code.should eq(429)
    over.body.should eq(%({"error":"slow down"}))
  end

  it "starts a new window once the period has passed" do
    Runcobo::RateLimit.hit("spec", 1, 50.milliseconds).should be_nil
    Runcobo::RateLimit.hit("spec", 1, 50.milliseconds).should_not be_nil
    sleep 60.milliseconds
    Runcobo::RateLimit.hit("spec", 1, 50.milliseconds).should be_nil
  end
end
