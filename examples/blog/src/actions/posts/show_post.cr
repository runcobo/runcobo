class Posts::ShowPost < Blog::BaseAction
  get "/posts/:id"

  call do
    input = validate(ShowPostContract)
    if post = store.get_post?(id: input.id)
      comments = store.list_comments_for_post(post_id: post.id)
      render
    else
      not_found "post"
    end
  end
end
