-- name: ListCommentsForPost :many
SELECT id, post_id, author, body, created_at FROM comments
WHERE post_id = sqlc.arg(post_id)
ORDER BY id;

-- Loads the comments of a whole page of posts at once, instead of one query
-- per post (the N+1 problem).
-- name: ListCommentsForPosts :many
SELECT id, post_id, author, body, created_at FROM comments
WHERE post_id = ANY(sqlc.arg(post_ids)::bigint[])
ORDER BY id;

-- Inserts only when the post exists, so a missing post is a nil result
-- rather than a foreign key error.
-- name: CreateComment :one
INSERT INTO comments (post_id, author, body)
SELECT posts.id, sqlc.arg(author), sqlc.arg(body) FROM posts WHERE posts.id = sqlc.arg(post_id)
RETURNING comments.id, comments.post_id, comments.author, comments.body, comments.created_at;
