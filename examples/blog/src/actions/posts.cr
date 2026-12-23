abstract class Posts < Blog::BaseAction
  get "/posts", :list_posts do
    input = validate(ListPostsContract)
    pagination = Runcobo::Pagination.new(input.page, input.per_page)
    posts = store.list_posts(row_limit: pagination.per_page, row_offset: pagination.offset)
    total = store.count_posts.total
    # One query for the comments of every post on the page, not one per post.
    comments = store.list_comments_for_posts(post_ids: posts.map(&.id.as(Int64?))).group_by(&.post_id)
    render
  end

  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)
    if post = store.get_post?(id: input.id)
      comments = store.list_comments_for_post(post_id: post.id)
      render
    else
      not_found "post"
    end
  end

  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end

  patch "/posts/:id", :update_post, before: authenticate do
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

  delete "/posts/:id", :delete_post, before: authenticate do
    input = validate(DeletePostContract)
    if store.delete_post(id: input.id) > 0
      render_empty status_code: 204
    else
      not_found "post"
    end
  end
end
