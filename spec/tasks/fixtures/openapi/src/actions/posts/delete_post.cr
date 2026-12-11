class Posts::DeletePost < BaseAction
  delete "/posts/:id"

  call do
    render_empty status_code: 204
  end
end
