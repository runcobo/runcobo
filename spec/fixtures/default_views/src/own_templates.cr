# An application with its Jbuilder templates in another directory than its views.
require "../../../../src/runcobo"

Runcobo.views "views", engine: :water
Jbuilder.templates "src/views"

record Post, id : Int64, title : String

class Posts::ShowPost < BaseAction
  get "/posts/:id"

  call do
    post = Post.new(1_i64, "Hello")
    puts render_to_string "posts/show_post", dir: "src/views", engine: :jbuilder
    render_empty
  end
end

context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/posts/1"), HTTP::Server::Response.new(IO::Memory.new))
Posts::ShowPost.new(context).call
