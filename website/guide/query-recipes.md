---
description: SQL and Crystal for everyday queries — optional filters, joins, counts, partial updates and transactions.
---

# Query Recipes

Each recipe is a query for `db/queries/` and the call that uses it. Run `bin/cobo generate` in between. They use the posts and comments of the [tutorial](/guide/example), and PostgreSQL's SQL.

## Filter by whatever the client sends {#optional-filters}

One query can serve every combination. Each condition is skipped when its parameter is `NULL`:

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

An optional field in a contract is `nil` when it's left out, so it goes straight in:

```crystal [src/contracts/comments/search_comments_contract.cr]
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

```crystal [src/actions/comments.cr]
get "/comments", :search_comments do
  input = validate(SearchCommentsContract)
  pagination = Runcobo::Pagination.new(input.page, input.per_page)
  comments = store.search_comments(post_id: input.post_id, author: input.author, query: input.q,
    row_limit: pagination.per_page, row_offset: pagination.offset)
  render
end
```

The casts, such as `::bigint`, tell sqlc the type of a parameter that may be `NULL`.

## Get a row with its parent

`sqlc.embed(table)` gives you a table's columns as an object of their own:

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
end
```

The generator can't always tell an inner join from an outer one, so both are nilable. After an inner `JOIN` they're always there.

For the other direction, a post with its comments, a join repeats the post on every row. Load the comments in [one batch](/guide/n-plus-one#need-the-rows-load-them-in-one-batch) instead.

## Count

```sql [db/queries/comments.sql]
-- name: CountCommentsByAuthor :many
SELECT author, count(*) AS comments_count
FROM comments
GROUP BY author
ORDER BY comments_count DESC;
```

Each row's `comments_count` is an `Int64`. For one number, use `:one` and `SELECT count(*) AS total`, then `store.count_posts.total`.

## Change only what was sent {#partial-updates}

A `PATCH` must leave alone what the client didn't mention. Pass the query a flag for each field:

```sql [db/queries/posts.sql]
-- name: UpdatePost :one
UPDATE posts SET
  title = CASE WHEN sqlc.arg(title_present)::boolean THEN sqlc.narg(title)::text ELSE title END,
  body  = CASE WHEN sqlc.arg(body_present)::boolean  THEN sqlc.narg(body)::text  ELSE body  END,
  updated_at = now()
WHERE id = sqlc.arg(id)
RETURNING id, title, body, created_at, updated_at;
```

The contract's [`_present?` methods](/guide/contracts#not-sent-or-null) are those flags:

```crystal [src/actions/posts.cr]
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
```

For a column that can be `NULL`, declare its field `nullable: true`. Then sending `null` clears it, and leaving it out keeps it.

## Save several things together

```crystal
post = store.transaction do |tx|
  created = tx.create_post(title: input.title.strip, body: input.body)
  tx.create_comment(post_id: created.id, author: input.author, body: input.comment)
  created
end.not_nil!
render_json({id: post.id}, status_code: 201)
```

- Call the queries on `tx`. Those on `store` aren't part of the transaction.
- An exception undoes everything.
- Render after the block, so nobody sees data that was undone.

The result is nilable because `raise DB::Rollback` leaves a transaction quietly. If you never do that, `.not_nil!` is safe.

If the database refuses a row, as with a duplicate, [answer that error](/guide/errors#errors-only-the-database-can-find).

## What SQL-first costs

You write a query even for the simplest read. A query's shape is fixed when you generate it, so another sort column or set of joins is another query. And rows don't know each other: you load related ones yourself.

What you get for it: the SQL in your files is the SQL that runs. You can use all of your database, such as window functions, `JSONB` and `ON CONFLICT`. And when a column is renamed, the build breaks, not production.

## More

The crsql guides cover [bulk inserts and `COPY`](https://shootingfly.github.io/sqlc-gen-crystal/guide/batches) and [other kinds of queries](https://shootingfly.github.io/sqlc-gen-crystal/guide/queries).
