require "../../../src/runcobo"

class FixtureGroup < BaseAction
  get "/items"

  get "/items/all", :list_items do
    render_plain "ok"
  end
end

context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/"), HTTP::Server::Response.new(IO::Memory.new))
Runcobo::RouteHandler.new.call(context)
