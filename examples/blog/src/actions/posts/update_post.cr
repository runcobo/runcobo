class Posts::UpdatePost < Blog::AdminAction
  patch "/posts/:id"

  call do
    input = validate(UpdatePostContract)
    post = store.update_post?(id: input.id,
      title: input.title.try(&.strip), title_present: input.title_present?,
      body: input.body, body_present: input.body_present?)
    if post
      render
    else
      not_found "post"
    end
  end
end
