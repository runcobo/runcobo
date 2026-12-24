require "../../../src/runcobo"

class FixtureGroup < BaseAction
  get "/items", :list_items do
    render_plain "ok"
  end
end

class FixtureGroup::ShowItem < FixtureGroup
  get "/items/:id"
end

context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/"), HTTP::Server::Response.new(IO::Memory.new))
Runcobo::RouteHandler.new.call(context)
