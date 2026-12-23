---
description: Turn page and per_page input into offsets and limits with Runcobo::Pagination and a LIMIT/OFFSET query, or page by cursor with Runcobo::CursorPagination.
---

# Pagination

A paginated list takes three pieces: a contract that bounds the input, `Runcobo::Pagination` to turn it into a limit and an offset, and a query that takes `LIMIT` and `OFFSET`. This is how the [blog example](/guide/example#_5-listing-posts) lists posts.

The query casts its offset to `bigint`:

```sql [db/queries/posts.sql]
-- name: ListPosts :many
SELECT id, title, body, created_at FROM posts
ORDER BY id DESC
LIMIT sqlc.arg(row_limit) OFFSET sqlc.arg(row_offset)::bigint;
```

The contract rejects a page below 1 and a page size outside 1–100 with a `422`:

```crystal [src/contracts/posts/list_posts_contract.cr]
class Posts::ListPostsContract < RequestValidation::Contract
  schema do
    optional :page, Int32, gteq: 1
    optional :per_page, Int32, gteq: 1, lteq: 100
  end
end
```

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts", :list_posts do
    input = validate(ListPostsContract)
    pagination = Runcobo::Pagination.new(input.page, input.per_page)
    posts = store.list_posts(row_limit: pagination.per_page, row_offset: pagination.offset)
    total = store.count_posts.total
    render
  end
end
```

`pagination.offset` is an `Int64`: a page can be as high as `Int32::MAX`, and multiplied by the page size it no longer fits in an `Int32`. Without the cast, sqlc types `OFFSET` as a 32-bit integer and you'd have to convert the offset, which raises on a large page number. With `::bigint`, the generated method takes `row_offset : Int64` and the offset passes straight through. A page past the end returns no rows.

(The blog's action also loads each post's comments in one query — see [Avoiding N+1 Queries](/guide/n-plus-one#need-the-related-rows-load-them-in-one-batch).)

## Total count

Clients need the total to show the number of pages. Count with a second query:

```sql [db/queries/posts.sql]
-- name: CountPosts :one
SELECT count(*) AS total FROM posts;
```

`store.count_posts.total` is an `Int64`. Return it with the page and page size, next to the items:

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

```json
{"posts": [...], "meta": {"page": 2, "per_page": 20, "total": 41}}
```

## Defaults

`Runcobo::Pagination` fills in what the client left out — page `1` and `20` per page — and computes the offset:

| Input `page`, `per_page` | `page` | `per_page` | `offset` |
| --- | --- | --- | --- |
| `nil`, `nil` | 1 | 20 | 0 |
| `3`, `10` | 3 | 10 | 20 |
| `2`, `nil` | 2 | 20 | 20 |

It never raises: a value the contract would reject, such as page `0` or a page size of `500`, is clamped to page `1` or to `max_per_page`. Change the defaults with `default_per_page:` and `max_per_page:`, and keep the contract's `lteq:` in step with `max_per_page:`:

```crystal
Runcobo::Pagination.new(input.page, input.per_page, default_per_page: 50, max_per_page: 200)
```

## In-memory lists

`slice` returns the current page of an array:

```crystal
pagination = Runcobo::Pagination.new(2, 10)
pagination.slice((1..35).to_a)   # => [11, 12, ..., 20]
```

## Cursor pagination

Page numbers get slow deep into a large table, because the database still reads and skips every row before the `OFFSET`, and rows inserted between requests shift the pages. Cursor (keyset) pagination starts each page after the last row of the one before, by the values of the columns it's sorted on. It can only move forward one page at a time: there's no page number, no previous page and no total.

The order must be unique, so end it with the primary key, and give the table an index on the same columns in the same direction:

```sql [db/queries/posts.sql]
-- name: ListPostsByCursor :many
SELECT id, title, body, created_at FROM posts
WHERE sqlc.narg(after_id)::bigint IS NULL
   OR (created_at, id) < (sqlc.narg(after_created_at)::timestamptz, sqlc.narg(after_id)::bigint)
ORDER BY created_at DESC, id DESC
LIMIT sqlc.arg(row_limit);
```

The contract takes the cursor as a string:

```crystal [src/contracts/posts/list_posts_contract.cr]
class Posts::ListPostsContract < RequestValidation::Contract
  schema do
    optional :cursor, String
    optional :per_page, Int32, gteq: 1, lteq: 100
  end
end
```

`Runcobo::CursorPagination` reads the values out of the cursor with `get?`, by name and type, and `next` writes the cursor for the following page from the last row:

```crystal [src/actions/posts.cr]
get "/posts", :list_posts do
  input = validate(ListPostsContract)
  cursor = Runcobo::CursorPagination.new(input.cursor, input.per_page)
  posts = store.list_posts_by_cursor(
    after_created_at: cursor.get?(:created_at, Time),
    after_id: cursor.get?(:id, Int64),
    row_limit: cursor.per_page)
  next_cursor = cursor.next(posts) { |post| {created_at: post.created_at, id: post.id} }
  render
end
```

```crystal [src/views/posts/list_posts.jbuilder]
json.array!("posts", posts) do |json, post|
  json.partial! "posts/partials/post", post: post
end
json.meta do |json|
  json.per_page cursor.per_page
  json.next_cursor next_cursor
end
```

```json
{"posts": [...], "meta": {"per_page": 20, "next_cursor": "eyJjcmVhdGVkX2F0Ijoi..."}}
```

The client sends `next_cursor` back as `?cursor=` for the next page.

- **`get?`** returns `nil` on the first page, when there's no cursor, so the query's `IS NULL` branch returns the first rows. Values are `String`, `Int32`, `Int64`, `Float64`, `Bool` or `Time`.
- **`next`** returns `nil` when the page is shorter than `per_page`. A last page that happens to be full gets a cursor, and the request after it returns an empty list.
- **The cursor** is the Base64 of those values as JSON. A cursor that can't be read, lacks a value `get?` asks for, or holds the wrong type is a `422`, like invalid input. It isn't signed: changing it only moves where the page starts, inside what the query's `WHERE` allows.
- **Page size** follows the same rules as `Pagination`, with `default_per_page:` and `max_per_page:`.

Sorting by the primary key alone takes one value:

```sql
WHERE sqlc.narg(after_id)::bigint IS NULL OR id < sqlc.narg(after_id)
ORDER BY id DESC
```

```crystal
posts = store.list_posts_by_cursor(after_id: cursor.get?(:id, Int64), row_limit: cursor.per_page)
next_cursor = cursor.next(posts) { |post| {id: post.id} }
```

### Mixed directions

`(a, b) < (?, ?)` compares the columns together, so it works only when they're sorted the same way. PostgreSQL, MySQL and SQLite all support it. When they're not — names A to Z, then newest first — write the comparison out:

```sql
WHERE sqlc.narg(after_id)::bigint IS NULL
   OR name > sqlc.narg(after_name)::text
   OR (name = sqlc.narg(after_name)::text AND id < sqlc.narg(after_id)::bigint)
ORDER BY name ASC, id DESC
```

