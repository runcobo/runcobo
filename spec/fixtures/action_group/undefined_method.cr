require "../../../src/runcobo"

abstract class FixtureGroup < BaseAction
  get "/items/:id", :show_item do
    id = request.path
    render_plain load_item(id)
  end
end

context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/"), HTTP::Server::Response.new(IO::Memory.new))
FixtureGroup::ShowItem.new(context).call
