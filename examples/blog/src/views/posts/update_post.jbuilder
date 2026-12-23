json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
