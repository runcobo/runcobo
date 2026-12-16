---
description: Common crsql query patterns — optional filters, joins, aggregates, partial updates and transactions.
---

# Query Recipes

Patterns for the queries most applications need. Each one builds on the posts and comments from [Database Access](/guide/database): a query in `db/queries/`, then `bin/cobo generate`, then a call from an action. The SQL uses PostgreSQL syntax; adapt it to your engine's dialect on [MySQL or SQLite](/guide/database#mysql-and-sqlite).

## Optional filters

A list endpoint with optional filters uses nullable parameters (`sqlc.narg`) where `NULL` means "don't filter". Searching comments by post, by author and by text:

```sql [db/queries/comments.sql]
-- name: SearchComments :many
SELECT id, post_id, author, body, created_at
FROM comments
WHERE (sqlc.narg(post_id)::bigint IS NULL OR post_id = sqlc.narg(post_id))
  AND (sqlc.narg(author)::text IS NULL OR author = sqlc.narg(author))
  AND (sqlc.narg(query)::text IS NULL OR body ILIKE '%' || sqlc.narg(query) || '%')
ORDER BY id DESC
LIMIT sqlc.arg(row_limit) OFFSET sqlc.arg(row_offset)::bigint;
```

The `::bigint` / `::text` casts tell sqlc each parameter's type; using the same name twice reuses one parameter. The generated method takes nilable arguments, so optional contract fields pass straight through:

```crystal [src/actions/comments/search_comments_contract.cr]
class Comments::SearchCommentsContract < RequestValidation::Contract
  schema do
    optional :post_id, Int64
    optional :author, String, filled: true
    optional :q, String, filled: true
    optional :page, Int32, gteq: 1
    optional :per_page, Int32, gteq: 1, lteq: 100
  end
end
```

```crystal [src/actions/comments/search_comments.cr]
class Comments::SearchComments < Blog::BaseAction
  get "/comments"

  call do
    input = validate(SearchCommentsContract)
    pagination = Runcobo::Pagination.new(input.page, input.per_page)
    comments = store.search_comments(post_id: input.post_id, author: input.author, query: input.q,
      row_limit: pagination.per_page, row_offset: pagination.offset)
    render
  end
end
```

```crystal [src/actions/comments/search_comments.jbuilder]
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

`/comments`, `/comments?author=Ada` and `/comments?post_id=3&q=crystal` all run this one query. [Pagination](/guide/pagination) explains the `LIMIT`/`OFFSET` part.

## Related rows: a JOIN

`sqlc.embed(table)` returns a table's columns as a nested struct. The latest comments, each with its post:

```sql [db/queries/comments.sql]
-- name: ListLatestCommentsWithPost :many
SELECT sqlc.embed(comments), sqlc.embed(posts)
FROM comments
JOIN posts ON posts.id = comments.post_id
ORDER BY comments.id DESC
LIMIT sqlc.arg(row_limit);
```

```crystal
store.list_latest_comments_with_post(row_limit: 10).each do |row|
  comment = row.comments.not_nil!
  post = row.posts.not_nil!
  # comment.author, post.title
end
```

The embedded fields are typed nilable because the generator can't always tell inner from outer joins; after an inner `JOIN` they're always present. A one-to-many join repeats the parent on every row — here, a post appears once per comment.

To attach the related rows to each item of a list, such as each post's comments, load them in one batch instead — see [Avoiding N+1 Queries](/guide/n-plus-one#need-the-related-rows-load-them-in-one-batch).

## Counts and aggregates

```sql [db/queries/posts.sql]
-- name: CountPosts :one
SELECT count(*) AS total FROM posts;
```

```sql [db/queries/comments.sql]
-- name: CountCommentsByAuthor :many
SELECT author, count(*) AS comments_count
FROM comments
GROUP BY author
ORDER BY comments_count DESC;
```

`store.count_posts.total` and each row's `comments_count` are `Int64`. For a count next to each item of a list, such as the comments of each post, see [Avoiding N+1 Queries](/guide/n-plus-one#need-a-number-or-a-few-columns-join).

## Partial updates

For `PATCH`, an omitted field must be left alone. Contracts tell "omitted" apart with `<field>_present?` ([details](/guide/contracts#missing-vs-null)); pass that flag to the query:

```sql [db/queries/posts.sql]
-- name: UpdatePost :one
UPDATE posts SET
  title = CASE WHEN sqlc.arg(title_present)::boolean THEN sqlc.narg(title)::text ELSE title END,
  body  = CASE WHEN sqlc.arg(body_present)::boolean  THEN sqlc.narg(body)::text  ELSE body  END,
  updated_at = now()
WHERE id = sqlc.arg(id)
RETURNING id, title, body, created_at, updated_at;
```

```crystal [src/actions/posts/update_post_contract.cr]
class Posts::UpdatePostContract < RequestValidation::Contract
  schema do
    required :id, Int64                                               # from the path
    optional :title, String, filled: true, strip: true, max_size: 200 # from the body
    optional :body, String, filled: true, max_size: 20_000
  end
end
```

```crystal [src/actions/posts/update_post.cr]
class Posts::UpdatePost < Blog::AdminAction
  patch "/posts/:id"

  call do
    input = validate(UpdatePostContract)
    post = store.update_post?(id: input.id,
      title: input.title.try(&.strip), title_present: input.title_present?,
      body: input.body, body_present: input.body_present?)
    if post
      render
    else
      render_json({error: "post_not_found"}, status_code: 404)
    end
  end
end
```

Its template renders the post partial, as `show_post.jbuilder` does. One contract covers the whole request: `validate` merges the path parameters with the body, so `id` comes from `/posts/:id`. `{"title":"Hi"}` changes the title and keeps the body.

Both columns are `NOT NULL`, so the contract doesn't accept `null`. For a nullable column, declare the field `nullable: true`: an explicit `null` is then present and clears the column, while an omitted field still keeps it.

## Transactions

Group writes that must succeed or fail together in `store.transaction`. Creating a post together with its first comment:

```crystal [src/actions/posts/create_post_with_comment_contract.cr]
class Posts::CreatePostWithCommentContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
    required :author, String, filled: true, strip: true, max_size: 100
    required :comment, String, filled: true, max_size: 2_000
  end
end
```

```crystal [src/actions/posts/create_post_with_comment.cr]
class Posts::CreatePostWithComment < Blog::AdminAction
  post "/posts/with_comment"

  call do
    input = validate(CreatePostWithCommentContract)
    post = store.transaction do |tx|
      created = tx.create_post(title: input.title, body: input.body)
      tx.create_comment(post_id: created.id, author: input.author, body: input.comment)
      created
    end.not_nil!
    render_json({id: post.id}, status_code: 201)
  end
end
```

Every call on `tx` uses the same connection and commits together; an exception inside the block rolls everything back. Render **after** the block, so a client never sees data that was rolled back.

`transaction` returns the block's value as a nilable type: it's `nil` only if you roll back deliberately with `raise DB::Rollback`. When you don't do that, `.not_nil!` is safe.

To turn a constraint violation into a response — a duplicate, a missing parent row — rescue the database error in the action; [Error Handling](/guide/errors#expected-errors-respond-explicitly) shows how.

## More

[Code Generation](/cli/codegen#what-gets-generated) lists every kind of query and what its method returns. For batch inserts and `COPY` bulk import, see the crsql [query guide](https://github.com/shootingfly/sqlc-gen-crystal/blob/main/docs/queries.md). The [blog example](/guide/example) is a complete, tested application. Coming from Rails? The [Rails → Runcobo Map](/migrate/rails-map#data-active-record) shows where Active Record's pieces went.

**What SQL-first gains you:** the SQL in `db/queries/` is exactly what runs, so N+1 problems are visible as a query inside a loop. Queries are checked against your migrations when you generate, and every call is checked by the compiler — renaming a column breaks the build, not production. And you can use all of PostgreSQL: CTEs, window functions, `JSONB`, `ON CONFLICT`.

**What it costs:** you write SQL for each operation, including simple CRUD. A query's shape is fixed when you generate — values can vary freely, but a different `ORDER BY` column or set of joins per request means a separate query for each variant. And rows don't link to each other; you load related data explicitly.
