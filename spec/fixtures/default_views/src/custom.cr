# An application that chooses its own view root, although src/actions exists.
require "../../../../src/runcobo"

Runcobo.views "views"

class Posts::ShowPost < BaseAction
  get "/posts/:id"

  call do
    puts render_to_string
    render_empty
  end
end

context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/posts/1"), HTTP::Server::Response.new(IO::Memory.new))
Posts::ShowPost.new(context).call
