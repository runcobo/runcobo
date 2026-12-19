require "./contracts"

class FixtureAction < BaseAction
  rescue_from Reference, with: handle

  call do
    render_plain "ok"
  end

  private def handle(error)
    render_plain "caught"
  end
end

context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/"), HTTP::Server::Response.new(IO::Memory.new))
FixtureAction.new(context).call
