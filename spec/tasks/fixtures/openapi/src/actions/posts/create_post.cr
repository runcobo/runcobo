class Posts::CreatePost < BaseAction
  post "/posts"

  call do
    input = validate(CreatePostContract)
    cover = uploads("cover").first?
    post = {id: 1_i64, title: input.title}
    render :create_post, status_code: 201
  end

  openapi do
    summary "Create a post"
    desc "Requires sign-in."
    file :cover, optional: true, desc: "Cover image", eg: "cover.png", content_types: ["image/png", "image/jpeg"]
    header "X-Device-Id", required: true, desc: "Device ID", eg: "ios-123"
    response 201, :create_post
    response 409, desc: "The author already has a post with this title"
    ext({"x-apifox-status" => "integrating"})
  end
end
