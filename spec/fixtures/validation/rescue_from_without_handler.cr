require "./contracts"

class FixtureAction < BaseAction
  rescue_from ArgumentError

  call do
    render_plain "ok"
  end
end

context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/"), HTTP::Server::Response.new(IO::Memory.new))
FixtureAction.new(context).call
