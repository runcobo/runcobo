# Anyone can comment; only the admin token can change posts.
class Comments::CreateComment < Blog::BaseAction
  post "/posts/:post_id/comments"

  call do
    input = validate(CreateCommentContract)
    if comment = store.create_comment?(post_id: input.post_id, author: input.author.strip, body: input.body)
      render status_code: 201
    else
      not_found "post"
    end
  end
end
