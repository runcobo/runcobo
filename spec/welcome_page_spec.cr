require "./spec_helper"
require "log/spec"

private def with_runcobo_env(value : String?, &)
  previous = ENV["RUNCOBO_ENV"]?
  value ? (ENV["RUNCOBO_ENV"] = value) : ENV.delete("RUNCOBO_ENV")
  yield
ensure
  previous ? (ENV["RUNCOBO_ENV"] = previous) : ENV.delete("RUNCOBO_ENV")
end

describe Runcobo::WelcomePage do
  it "is served at GET / in development" do
    Runcobo::WelcomePage.serve?(HTTP::Request.new("GET", "/"), development: true).should be_true
    Runcobo::WelcomePage.serve?(HTTP::Request.new("GET", "/posts"), development: true).should be_false
    Runcobo::WelcomePage.serve?(HTTP::Request.new("POST", "/"), development: true).should be_false
  end

  it "is never served outside development" do
    Runcobo::WelcomePage.serve?(HTTP::Request.new("GET", "/"), development: false).should be_false
  end

  it "answers an unmatched GET / with the page in development and a 404 otherwise" do
    {true => 200, false => 404}.each do |development, status|
      io = IO::Memory.new
      request = HTTP::Request.new("GET", "/")
      response = HTTP::Server::Response.new(io)
      handler = Runcobo::RouteNotFoundHandler.new
      with_runcobo_env(development ? "development" : "production") { handler.call(HTTP::Server::Context.new(request, response)) }
      response.close
      HTTP::Client::Response.from_io(io.rewind).status_code.should eq(status)
    end
  end

  it "matches the copy the docs embed" do
    # The Crystal version is the one that wrote the copy, so it isn't compared.
    crystal = /Crystal \d+\.\d+\.\d+[^<\s]*/
    committed = File.read(Path[__DIR__, "../website/public/welcome-page.html"])
    expected = Runcobo::WelcomePage.embeddable_html
    expected.should contain(%(<base target="_top">))
    unless committed.gsub(crystal, "Crystal") == expected.gsub(crystal, "Crystal")
      fail "website/public/welcome-page.html is out of date: run crystal run scripts/welcome_page.cr"
    end
  end

  it "renders a self-contained page with the versions" do
    io = IO::Memory.new
    response = HTTP::Server::Response.new(io)
    Runcobo::WelcomePage.render(response)
    response.close
    page = HTTP::Client::Response.from_io(io.rewind)
    page.status_code.should eq(200)
    page.content_type.should eq("text/html")
    page.body.should contain("You're on Runcobo!")
    page.body.should contain("Runcobo #{Runcobo::VERSION}")
    page.body.should contain("guide/cheatsheet")
    page.body.should contain("Star on GitHub")
    page.body.should_not contain("<script")
  end
end

describe Runcobo do
  it "reads the environment from RUNCOBO_ENV and defaults to development" do
    with_runcobo_env(nil) do
      Runcobo.env.should eq("development")
      Runcobo.env_set?.should be_false
      Runcobo.development?.should be_true
      Runcobo.production?.should be_false
    end
    with_runcobo_env("") do
      Runcobo.env.should eq("development")
      Runcobo.env_set?.should be_false
    end
    with_runcobo_env("production") do
      Runcobo.env_set?.should be_true
      Runcobo.production?.should be_true
      Runcobo.local?.should be_false
    end
    with_runcobo_env("development") do
      Runcobo.development?.should be_true
      Runcobo.production?.should be_false
    end
    with_runcobo_env("test") do
      Runcobo.test?.should be_true
      Runcobo.local?.should be_true
    end
    with_runcobo_env("development") { Runcobo.local?.should be_true }
    with_runcobo_env("staging") do
      Runcobo.env.should eq("staging")
      Runcobo.staging?.should be_true
      Runcobo.development?.should be_false
      Runcobo.production?.should be_false
      Runcobo.local?.should be_false
    end
    with_runcobo_env(nil) { Runcobo.local?.should be_true }
  end
end

describe Runcobo::Server do
  it "shows a wildcard host as a clickable localhost URL" do
    server = Runcobo::Server.new
    server.port = 3000
    server.url.should eq("http://localhost:3000")
    server.host = "127.0.0.1"
    server.url.should eq("http://127.0.0.1:3000")
    server.host = "::1"
    server.url.should eq("http://[::1]:3000")
    server.cert = "c.crt"
    server.url.should eq("https://[::1]:3000")
  end

  it "logs the environment at startup and warns when RUNCOBO_ENV is not set" do
    {nil => "development", "production" => "production"}.each do |value, env|
      with_runcobo_env(value) do
        Log.capture("runcobo") do |logs|
          server = Runcobo::Server.new([] of HTTP::Handler)
          server.host = "127.0.0.1"
          server.port = 0
          spawn { server.listen }
          until server.instance.listening?
            Fiber.yield
          end
          logs.check(:info, /\(#{env}\) is listening on/)
          if value
            logs.empty
          else
            logs.next(:warn, /RUNCOBO_ENV is not set/)
          end
        ensure
          server.try &.close
        end
      end
    end
  end

  it "reports the port the system chose for port 0" do
    server = Runcobo::Server.new([] of HTTP::Handler)
    server.host = "127.0.0.1"
    server.port = 0
    spawn { server.listen }
    until server.instance.listening?
      Fiber.yield
    end
    server.port.should eq(server.instance.addresses.first.as(Socket::IPAddress).port)
    server.port.should_not eq(0)
    server.url.should eq("http://127.0.0.1:#{server.port}")
  ensure
    server.try &.close
  end
end
