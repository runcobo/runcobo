require "../../../src/runcobo"

class FixtureGroup < BaseAction
  route "LINK", "/items"
end

context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/"), HTTP::Server::Response.new(IO::Memory.new))
Runcobo::RouteHandler.new.call(context)
