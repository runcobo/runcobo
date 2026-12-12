require "./spec_helper"

class CORSFixtureHandler
  include HTTP::Handler
  property calls = 0
  property fail_request = false

  def call(context)
    @calls += 1
    raise "fixture failure" if fail_request
    context.response.print("ok")
  end
end

private def cors_call(handler : Runcobo::CORSHandler, method = "GET", headers = HTTP::Headers.new, *, fixture = CORSFixtureHandler.new, error_handler = false)
  chain = [handler] of HTTP::Handler
  chain << Runcobo::ErrorHandler.new if error_handler
  chain << fixture
  io = IO::Memory.new
  response = HTTP::Server::Response.new(io)
  context = HTTP::Server::Context.new(HTTP::Request.new(method, "/posts", headers), response)
  HTTP::Server.build_middleware(chain).call(context)
  response.close
  HTTP::Client::Response.from_io(io.rewind)
end

private def preflight_headers(origin = "https://app.example.com")
  HTTP::Headers{"Origin" => origin, "Access-Control-Request-Method" => "PATCH", "Access-Control-Request-Headers" => "content-type"}
end

describe Runcobo::CORSHandler do
  handler = Runcobo::CORSHandler.new(origins: ["https://app.example.com", /\Ahttps:\/\/[a-z0-9-]+\.preview\.example\.com\z/])

  it "passes requests without an Origin through untouched" do
    fixture = CORSFixtureHandler.new
    response = cors_call(handler, fixture: fixture)
    response.body.should eq("ok")
    response.headers["Access-Control-Allow-Origin"]?.should be_nil
    response.headers["Vary"]?.should be_nil
    fixture.calls.should eq(1)
  end

  it "allows a listed origin on a simple request" do
    response = cors_call(handler, headers: HTTP::Headers{"Origin" => "https://app.example.com"})
    response.body.should eq("ok")
    response.headers["Access-Control-Allow-Origin"].should eq("https://app.example.com")
    response.headers["Access-Control-Expose-Headers"].should eq("X-Request-Id")
    response.headers["Access-Control-Allow-Credentials"]?.should be_nil
    response.headers["Vary"].should eq("Origin")
  end

  it "matches regular expressions against the whole origin" do
    allowed = cors_call(handler, headers: HTTP::Headers{"Origin" => "https://pr-12.preview.example.com"})
    allowed.headers["Access-Control-Allow-Origin"].should eq("https://pr-12.preview.example.com")
    handler.allowed?("https://pr-12.preview.example.com.evil.test").should be_false
    Runcobo::CORSHandler.new(origins: [/https:\/\/a\.test/]).allowed?("https://a.test.evil.test").should be_false
  end

  it "sends no CORS headers to other origins but still runs the action" do
    fixture = CORSFixtureHandler.new
    response = cors_call(handler, headers: HTTP::Headers{"Origin" => "https://evil.test"}, fixture: fixture)
    response.body.should eq("ok")
    response.headers["Access-Control-Allow-Origin"]?.should be_nil
    response.headers["Vary"].should eq("Origin")
    fixture.calls.should eq(1)
  end

  it "answers preflight requests without reaching the routes" do
    fixture = CORSFixtureHandler.new
    response = cors_call(handler, "OPTIONS", preflight_headers, fixture: fixture)
    response.status_code.should eq(204)
    response.body.should be_empty
    response.headers["Access-Control-Allow-Origin"].should eq("https://app.example.com")
    response.headers["Access-Control-Allow-Methods"].should eq("GET, HEAD, POST, PUT, PATCH, DELETE")
    response.headers["Access-Control-Allow-Headers"].should eq("Accept, Authorization, Content-Type")
    response.headers["Access-Control-Max-Age"].should eq("7200")
    response.headers["Vary"].should eq("Origin, Access-Control-Request-Method, Access-Control-Request-Headers")
    fixture.calls.should eq(0)
  end

  it "refuses preflight requests from other origins" do
    fixture = CORSFixtureHandler.new
    response = cors_call(handler, "OPTIONS", preflight_headers("https://evil.test"), fixture: fixture)
    response.status_code.should eq(403)
    response.headers["Access-Control-Allow-Origin"]?.should be_nil
    fixture.calls.should eq(0)
  end

  it "passes a plain OPTIONS request with an Origin to the routes" do
    fixture = CORSFixtureHandler.new
    cors_call(handler, "OPTIONS", HTTP::Headers{"Origin" => "https://app.example.com"}, fixture: fixture)
    fixture.calls.should eq(1)
  end

  it "allows credentials for listed origins" do
    with_credentials = Runcobo::CORSHandler.new(origins: ["https://app.example.com"], credentials: true, max_age: nil)
    response = cors_call(with_credentials, "OPTIONS", preflight_headers)
    response.headers["Access-Control-Allow-Credentials"].should eq("true")
    response.headers["Access-Control-Max-Age"]?.should be_nil
  end

  it "answers any origin with * and no Vary" do
    any = Runcobo::CORSHandler.new(origins: ["*"])
    response = cors_call(any, headers: HTTP::Headers{"Origin" => "https://anyone.test"})
    response.headers["Access-Control-Allow-Origin"].should eq("*")
    response.headers["Vary"]?.should be_nil
  end

  it "keeps CORS headers on errors rendered by ErrorHandler" do
    fixture = CORSFixtureHandler.new
    fixture.fail_request = true
    response = cors_call(handler, headers: HTTP::Headers{"Origin" => "https://app.example.com"}, fixture: fixture, error_handler: true)
    response.status_code.should eq(500)
    response.headers["Access-Control-Allow-Origin"].should eq("https://app.example.com")
    response.headers["Vary"].should eq("Origin")
  end

  it "rejects unsafe or mistyped configuration" do
    expect_raises(ArgumentError, /credentials/) { Runcobo::CORSHandler.new(origins: ["*"], credentials: true) }
    expect_raises(ArgumentError, /at least one origin/) { Runcobo::CORSHandler.new(origins: [] of String) }
    expect_raises(ArgumentError, /trailing slash/) { Runcobo::CORSHandler.new(origins: ["https://app.example.com/"]) }
    expect_raises(ArgumentError, /trailing slash/) { Runcobo::CORSHandler.new(origins: ["app.example.com"]) }
    expect_raises(ArgumentError, /max_age/) { Runcobo::CORSHandler.new(origins: ["*"], max_age: -1.second) }
  end
end
