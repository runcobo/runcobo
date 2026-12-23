---
description: Split a list into pages by number, or by cursor when the table is large.
---

# Pagination

Three small pieces make a list with pages: a contract that limits the input, `Runcobo::Pagination` that does the arithmetic, and a query with `LIMIT` and `OFFSET`.

```crystal [src/contracts/posts/list_posts_contract.cr]
class Posts::ListPostsContract < RequestValidation::Contract
  schema do
    optional :page, Int32, gteq: 1
    optional :per_page, Int32, gteq: 1, lteq: 100
  end
end
```

```crystal [src/actions/posts.cr]
get "/posts", :list_posts do
  input = validate(ListPostsContract)
  pagination = Runcobo::Pagination.new(input.page, input.per_page)
  posts = store.list_posts(row_limit: pagination.per_page, row_offset: pagination.offset)
  total = store.count_posts.total
  render
end
```

```sql [db/queries/posts.sql]
-- name: ListPosts :many
SELECT id, title, body, created_at FROM posts
ORDER BY id DESC
LIMIT sqlc.arg(row_limit) OFFSET sqlc.arg(row_offset)::bigint;

-- name: CountPosts :one
SELECT count(*) AS total FROM posts;
```

```crystal [src/views/posts/list_posts.jbuilder]
json.array!("posts", posts) do |json, post|
  json.partial! "posts/partials/post", post: post
end
json.meta do |json|
  json.page pagination.page
  json.per_page pagination.per_page
  json.total total
end
```

`GET /posts?page=2` answers with

```json
{"posts": [...], "meta": {"page": 2, "per_page": 20, "total": 41}}
```

Keep the `::bigint` on the offset. A high page number times the page size doesn't fit in 32 bits, and `pagination.offset` is an `Int64`.

## Defaults and limits

Without input, you get page 1 with 20 items. The most is 100 per page:

```crystal
Runcobo::Pagination.new(input.page, input.per_page, default_per_page: 50, max_per_page: 200)
```

If you raise `max_per_page:`, raise the contract's `lteq:` too. `Pagination` never raises: a value out of range becomes the nearest one allowed.

For an array you already have, `pagination.slice(items)` returns the current page.

## Pages by cursor

Page numbers have two problems on a big, busy table. The database reads and skips every row before the offset, so late pages are slow. And when someone adds a row, everything shifts, so a reader sees an item twice.

A **cursor** says "after this row" instead. It goes forward one page at a time, and there's no page number and no total.

```sql [db/queries/posts.sql]
-- name: ListPostsByCursor :many
SELECT id, title, body, created_at FROM posts
WHERE sqlc.narg(after_id)::bigint IS NULL OR id < sqlc.narg(after_id)
ORDER BY id DESC
LIMIT sqlc.arg(row_limit);
```

```crystal [src/contracts/posts/list_posts_contract.cr]
class Posts::ListPostsContract < RequestValidation::Contract
  schema do
    optional :cursor, String
    optional :per_page, Int32, gteq: 1, lteq: 100
  end
end
```

```crystal [src/actions/posts.cr]
get "/posts", :list_posts do
  input = validate(ListPostsContract)
  cursor = Runcobo::CursorPagination.new(input.cursor, input.per_page)
  posts = store.list_posts_by_cursor(after_id: cursor.get?(:id, Int64), row_limit: cursor.per_page)
  next_cursor = cursor.next(posts) { |post| {id: post.id} }
  render
end
```

Send `next_cursor` to the client, which sends it back as `?cursor=` for the next page.

- `cursor.get?` reads a value from it: a `String`, `Int32`, `Int64`, `Float64`, `Bool` or `Time`. On the first page it's `nil`.
- `cursor.next` makes the next one from the last row. It's `nil` after a page that isn't full. If the last page happens to be full, the client asks once more and gets an empty list.
- A cursor that can't be read gets a `422`.
- It isn't secret or signed. Changing it only moves where the page starts, within what your `WHERE` allows.

### Sort by another column

Sort by the column, then by the primary key so that no two rows are equal. Give the table an index on both, in the same direction:

```sql
WHERE sqlc.narg(after_id)::bigint IS NULL
   OR (created_at, id) < (sqlc.narg(after_created_at)::timestamptz, sqlc.narg(after_id)::bigint)
ORDER BY created_at DESC, id DESC
```

```crystal
posts = store.list_posts_by_cursor(
  after_created_at: cursor.get?(:created_at, Time),
  after_id: cursor.get?(:id, Int64),
  row_limit: cursor.per_page)
next_cursor = cursor.next(posts) { |post| {created_at: post.created_at, id: post.id} }
```

Comparing two columns at once works only if they're sorted the same way. For names from A to Z, then newest first, spell it out:

```sql
WHERE sqlc.narg(after_id)::bigint IS NULL
   OR name > sqlc.narg(after_name)::text
   OR (name = sqlc.narg(after_name)::text AND id < sqlc.narg(after_id)::bigint)
ORDER BY name ASC, id DESC
```
