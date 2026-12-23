abstract class Comments < Blog::BaseAction
  # Anyone can comment; only the admin token can change posts.
  post "/posts/:post_id/comments", :create_comment do
    input = validate(CreateCommentContract)
    if comment = store.create_comment?(post_id: input.post_id, author: input.author.strip, body: input.body)
      render status_code: 201
    else
      not_found "post"
    end
  end
end
