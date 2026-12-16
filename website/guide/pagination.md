---
description: Turn page and per_page input into offsets and limits with a contract, Runcobo::Pagination and a LIMIT/OFFSET query, and return the total count.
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

```crystal [src/actions/posts/list_posts_contract.cr]
class Posts::ListPostsContract < RequestValidation::Contract
  schema do
    optional :page, Int32, gteq: 1
    optional :per_page, Int32, gteq: 1, lteq: 100
  end
end
```

```crystal [src/actions/posts/list_posts.cr]
class Posts::ListPosts < Blog::BaseAction
  get "/posts"

  call do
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

```crystal [src/actions/posts/list_posts.jbuilder]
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
