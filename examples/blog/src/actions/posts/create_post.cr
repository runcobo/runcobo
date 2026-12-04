class Posts::CreatePost < Blog::AdminAction
  post "/posts"

  call do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
