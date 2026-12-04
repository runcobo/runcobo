class Posts::DeletePost < Blog::AdminAction
  delete "/posts/:id"

  call do
    input = validate(DeletePostContract)
    if store.delete_post(id: input.id) > 0
      render_empty status_code: 204
    else
      not_found "post"
    end
  end
end
