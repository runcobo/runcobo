class Posts::ListPosts < Blog::BaseAction
  get "/posts"

  call do
    input = validate(ListPostsContract)
    pagination = Runcobo::Pagination.new(input.page, input.per_page)
    posts = store.list_posts(row_limit: pagination.per_page, row_offset: pagination.offset.to_i32)
    total = store.count_posts.total
    # One query for the comments of every post on the page, not one per post.
    comments = store.list_comments_for_posts(post_ids: posts.map(&.id.as(Int64?))).group_by(&.post_id)
    render
  end
end
