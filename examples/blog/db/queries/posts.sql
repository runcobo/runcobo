-- name: ListPosts :many
SELECT id, title, body, created_at FROM posts
ORDER BY id DESC
LIMIT sqlc.arg(row_limit) OFFSET sqlc.arg(row_offset)::bigint;

-- name: CountPosts :one
SELECT count(*) AS total FROM posts;

-- The home page shows each post with its number of comments: one query,
-- whatever the number of posts.
-- name: ListRecentPostsWithCommentCounts :many
SELECT posts.id, posts.title, posts.created_at, count(comments.id) AS comments_count
FROM posts
LEFT JOIN comments ON comments.post_id = posts.id
GROUP BY posts.id
ORDER BY posts.id DESC
LIMIT sqlc.arg(row_limit);

-- name: GetPost :one
SELECT id, title, body, created_at, updated_at FROM posts WHERE id = sqlc.arg(id);

-- name: CreatePost :one
INSERT INTO posts (title, body) VALUES (sqlc.arg(title), sqlc.arg(body))
RETURNING id, title, body, created_at, updated_at;

-- An omitted field keeps its value; see Posts::UpdatePostContract.
-- name: UpdatePost :one
UPDATE posts SET
  title = CASE WHEN sqlc.arg(title_present)::boolean THEN sqlc.narg(title)::text ELSE title END,
  body  = CASE WHEN sqlc.arg(body_present)::boolean  THEN sqlc.narg(body)::text  ELSE body  END,
  updated_at = now()
WHERE id = sqlc.arg(id)
RETURNING id, title, body, created_at, updated_at;

-- name: DeletePost :execrows
DELETE FROM posts WHERE id = sqlc.arg(id);
