# Compiled from this directory, as an application without Runcobo.views.
require "../../../../src/runcobo"

record Post, id : Int64, title : String

class Posts::ShowPost < BaseAction
  get "/posts/:id"

  call do
    post = Post.new(1_i64, "Hello")
    puts render_to_string
    puts render_to_string layout: "envelope"
    render_empty
  end
end

context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/posts/1"), HTTP::Server::Response.new(IO::Memory.new))
Posts::ShowPost.new(context).call
