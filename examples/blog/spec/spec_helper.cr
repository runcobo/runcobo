require "spec"
# Before the application loads, so it sees the test environment even when the
# specs run through `crystal spec` instead of `bin/cobo test`.
ENV["RUNCOBO_ENV"] ||= "test"
require "../src/app"

ENV["BLOG_ADMIN_TOKEN"] = "test-token"

TEST_DB    = DB.open(ENV["DATABASE_URL"])
TEST_STORE = Blog::Store::Queries.new(TEST_DB)

# Start every example from empty tables.
Spec.before_each do
  TEST_DB.exec "TRUNCATE posts, comments RESTART IDENTITY CASCADE"
end

def dispatch(method : String, path : String, body : String? = nil, headers = HTTP::Headers.new,
             handler : HTTP::Handler = Blog::RouteHandler.new(TEST_STORE)) : HTTP::Client::Response
  request = HTTP::Request.new(method, path, headers, body)
  io = IO::Memory.new
  response = HTTP::Server::Response.new(io)
  handler.call(HTTP::Server::Context.new(request, response))
  response.close
  HTTP::Client::Response.from_io(io.rewind)
end

def json_headers
  HTTP::Headers{"Content-Type" => "application/json"}
end

def admin_headers
  HTTP::Headers{"Content-Type" => "application/json", "Authorization" => "Bearer test-token"}
end

def json(response : HTTP::Client::Response) : JSON::Any
  JSON.parse(response.body)
end
