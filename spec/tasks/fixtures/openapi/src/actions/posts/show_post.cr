class Posts::ShowPost < BaseAction
  get "/posts/:id"

  call do
    input = validate(ShowPostContract)
    post = {id: input.id, status: "draft", created_at: Time.utc, tags: ["a"], cover_url: nil}
    render
  end

  openapi do
    security :api_key, :bearer
    response 404, desc: "Post not found"
    deprecated
  end
end
