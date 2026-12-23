---
description: Spot a query that runs once per row, replace it with one, and keep it that way with a spec.
---

# Avoiding N+1 Queries

You load 20 posts, then load the comments of each one. That's 21 queries for a page, and 101 when it shows 100 posts. Each is quick, but together they make the page slower as your data grows.

In Runcobo you can see it happen. Nothing is loaded behind your back, so an N+1 is always a `store` call inside a loop, or inside a template's `array!` or `each`:

```crystal
posts.map do |post|
  comments = store.list_comments_for_post(post_id: post.id)   # ❌ one query per post
  {id: post.id, title: post.title, comments: comments.size}
end
```

There are two ways out. Choose by what you need.

## Need a number? Join

Let the database count:

```sql [db/queries/posts.sql]
-- name: ListRecentPostsWithCommentCounts :many
SELECT posts.id, posts.title, posts.created_at, count(comments.id) AS comments_count
FROM posts
LEFT JOIN comments ON comments.post_id = posts.id
GROUP BY posts.id
ORDER BY posts.id DESC
LIMIT sqlc.arg(row_limit);
```

One query, and each row has its `comments_count`. The `LEFT JOIN` keeps posts without comments, with a count of 0. The same works for a sum, a latest date, or a column of the parent.

## Need the rows? Load them in one batch

Fetch the comments of all the posts at once, then sort them out in Crystal:

```sql [db/queries/comments.sql]
-- name: ListCommentsForPosts :many
SELECT id, post_id, author, body, created_at FROM comments
WHERE post_id = ANY(sqlc.arg(post_ids)::bigint[])
ORDER BY id;
```

```crystal
posts = store.list_posts(row_limit: 20, row_offset: 0)
comments = store.list_comments_for_posts(post_ids: posts.map(&.id.as(Int64?))).group_by(&.post_id)

posts.each do |post|
  comments[post.id]? || [] of Blog::Store::ListCommentsForPostsRow   # this post's comments
end
```

Two queries, however many posts there are. An empty list of posts works too. For another level, do the same again with the IDs you just loaded.

`.as(Int64?)` is there because the generated method takes an `Array(Int64?)`, and Crystal doesn't accept an `Array(Int64)` in its place.

::: tip MySQL and SQLite
They have no `ANY(array)`. Write `WHERE post_id IN (sqlc.slice('post_ids'))`. It raises `ArgumentError` for an empty array, so skip the call when there are no posts.
:::

## Find one you missed

The [access log](/guide/logging#database-queries) shows `queries=N` for each request. If N grows with the page size, that's an N+1. A query that runs 10 times or more in one request also logs a `repeated_query` warning with its name.

## Prove it with a spec

The store can report every query it runs. Check the exact list, and an N+1 fails the build:

```crystal [spec/posts_spec.cr]
it "loads the comments of a page with a fixed number of queries" do
  3.times do |i|
    post = TEST_STORE.create_post(title: "Post #{i}", body: "...")
    TEST_STORE.create_comment?(post_id: post.id, author: "Ada", body: "Nice")
  end
  queries = [] of String
  store = TEST_STORE.with_observer(->(event : Blog::Store::QueryEvent) { queries << event.query_name; nil })

  dispatch("GET", "/posts", handler: Blog::RouteHandler.new(store)).status_code.should eq(200)

  queries.should eq(["ListPosts", "CountPosts", "ListCommentsForPosts"])
end
```

Create two or three rows at least. With one, an N+1 looks just like a batch.
