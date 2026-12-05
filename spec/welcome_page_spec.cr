require "./spec_helper"

describe Runcobo::WelcomePage do
  it "is served at GET / while the application has no routes of its own" do
    none = [Runcobo::Route.new("GET", "/healthcheck", "Runcobo::Healthcheck")]
    Runcobo::WelcomePage.serve?(HTTP::Request.new("GET", "/"), none).should be_true
    Runcobo::WelcomePage.serve?(HTTP::Request.new("GET", "/posts"), none).should be_false
    Runcobo::WelcomePage.serve?(HTTP::Request.new("POST", "/"), none).should be_false
  end

  it "is never served once a route exists" do
    routes = [
      Runcobo::Route.new("GET", "/healthcheck", "Runcobo::Healthcheck"),
      Runcobo::Route.new("GET", "/posts", "Posts::Index"),
    ]
    Runcobo::WelcomePage.serve?(HTTP::Request.new("GET", "/"), routes).should be_false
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
    page.body.should_not contain("<script")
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
