json.array!("posts", posts) do |json, post|
  json.partial! "posts/partials/post", post: post
  json.array!("comments", comments[post.id]? || [] of Blog::Store::ListCommentsForPostsRow) do |json, comment|
    json.partial! "comments/partials/comment", comment: comment
  end
end
json.meta do |json|
  json.page pagination.page
  json.per_page pagination.per_page
  json.total total
end
