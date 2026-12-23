---
description: Runcobo on one page — an endpoint and its files, contracts, responses, filters, SQL, templates and commands.
outline: [2, 2]
---

# Cheat Sheet

For when you know what you want and forgot how to write it. Each section links to its guide.

## Commands

| | |
| --- | --- |
| `bin/cobo dev` | Run the app, rebuild on save |
| `bin/cobo test` | Run the specs. `--prepare` migrates first |
| `bin/cobo generate` | SQL to Crystal methods. `--check` in CI |
| `bin/cobo db new create_posts` | New migration |
| `bin/cobo db migrate` / `rollback` / `status` | Apply, undo, list |
| `bin/cobo db prepare` / `seed` / `console` | Create and migrate, fill, open |
| `bin/cobo routes` | List routes |
| `bin/cobo openapi` | Write the API document |
| `bin/cobo console` / `runner FILE` / `task run NAME` | With the app loaded. Add `production` to use that database |
| `bin/cobo add deploy` / `openapi` / `queue` | Add a feature |

New project: `crystal init app blog`, add `runcobo` to `shard.yml`, `shards install`, `bin/cobo init`. [CLI](/cli/)

## An endpoint

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  before load_locale                             # for every action below

  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)           # bad input: 422, and the block stops
    if post = store.get_post?(id: input.id)
      render                                     # src/views/posts/show_post.jbuilder
    else
      render_json({error: "post_not_found"}, status_code: 404)
    end
  end

  post "/posts", :create_post, before: authenticate, rate_limit: {to: 10, within: 1.minute} do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

`:show_post` in `Posts` is `Posts::ShowPost`, with `src/contracts/posts/show_post_contract.cr` and `src/views/posts/show_post.jbuilder`. [Actions](/guide/actions) · [Structure](/guide/project-structure)

Written as a class, for several routes or other methods:

```crystal [src/actions/posts/export_post.cr]
class Posts::ExportPost < Posts
  get "/posts/:id/export"
  head "/posts/:id/export"

  call do
    # ...
  end
end
```

## In the block

| | |
| --- | --- |
| `request.headers["X-Key"]?` | A header, or `nil` |
| `response.headers["X-Key"] = value` | Set one, before rendering |
| `request.url`, `request.remote_ip` | Address and client, correct behind a [trusted proxy](/guide/proxies) |
| `request.request_id` | Also in the log and `X-Request-Id` |
| `raw_body` | The body as text |
| `upload("file")`, `uploads("files")` | [Uploaded files](/guide/uploads) |
| `session`, `cookies` | [Below](#sessions-and-cookies) |
| `h(value)` | Escape for HTML, in ECR |

## Contracts

```crystal
class Posts::UpdatePostContract < RequestValidation::Contract
  schema do
    required :id, Int64, gt: 0                                 # from the path
    optional :title, String, filled: true, strip: true, max_size: 200
    optional :bio, String, nullable: true                      # null clears it
    optional :tags, Array(String), max_size: 5
    optional :sort, String, allowed_values: ["newest", "oldest"]
    optional :address, AddressContract                         # an object
  end

  rule :title, :tags do |title, tags, errors|
    errors.add(:tags, :needs_title) if tags && !title
  end
end
```

| | |
| --- | --- |
| Types | `String` `Int32` `Int64` `Float64` `Bool` `Array(T)` `JSON::Any`, another contract |
| Text, arrays | `filled:` `min_size:` `max_size:` `size:` `allow_blank:`, and `strip:` `allowed_values:` for text |
| Numbers | `gt:` `gteq:` `lt:` `lteq:` |
| Was it sent? | `input.bio_present?` |
| Refuse unknown fields | `validate(Contract, strict: true)` |
| Contract with data | `validate(CreateTransferContract.new(limit))` |

Errors: `422` invalid, `400` unreadable, `413` too large, `415` wrong `Content-Type`. [Contracts](/guide/contracts)

## Responses

```crystal
render                                       # the action's template
render :summary, layout: nil                 # another one
render engine: :water, layout: "application" # HTML
render_json({ok: true}, status_code: 201)
render_plain "pong"
render_body csv, content_type: "text/csv"
render_file "report.pdf", content_type: "application/pdf"
render_empty status_code: 204
redirect "/posts"                            # 302
```

[Responses](/guide/responses)

## Filters

```crystal
private def authenticate
  unless signed_in?
    render_json({error: "unauthorized"}, status_code: 401)
    return byebye                            # stop here
  end
end
```

| | |
| --- | --- |
| One action | `before: authenticate`, `after: [record_view, count_view]`, `skip: load_locale` |
| A whole class | `before authenticate`, above its actions |
| Order | Base class, class, the action's `rate_limit:`, the action's `before:` |

A class's `before authenticate` runs ahead of an action's `rate_limit:`, so the requests it refuses aren't counted. [Filters](/guide/filters)

## SQL

```sql [db/queries/posts.sql]
-- name: GetPost :one
SELECT id, title FROM posts WHERE id = sqlc.arg(id);

-- name: ListPosts :many
SELECT id, title FROM posts ORDER BY id DESC
LIMIT sqlc.arg(row_limit) OFFSET sqlc.arg(row_offset)::bigint;

-- name: DeletePost :execrows
DELETE FROM posts WHERE id = sqlc.arg(id);
```

```crystal
store.get_post?(id: 1)                       # a row or nil. get_post raises
store.list_posts(row_limit: 20, row_offset: 0)
store.delete_post(id: 1)                     # how many were deleted
store.transaction { |tx| tx.create_post(title: "A", body: "B") }
```

`sqlc.narg(name)` for a value that may be `NULL`. [Database](/guide/database) · [Recipes](/guide/query-recipes) · [N+1](/guide/n-plus-one)

## Pages of a list

```crystal
pagination = Runcobo::Pagination.new(input.page, input.per_page)   # 1 and 20 by default
store.list_posts(row_limit: pagination.per_page, row_offset: pagination.offset)

cursor = Runcobo::CursorPagination.new(input.cursor, input.per_page)
posts = store.list_posts_by_cursor(after_id: cursor.get?(:id, Int64), row_limit: cursor.per_page)
next_cursor = cursor.next(posts) { |post| {id: post.id} }
```

[Pagination](/guide/pagination)

## Templates

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.array!("comments", comments) do |json, comment|
  json.id comment.id
end
```

```crystal [src/views/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
```

```crystal [src/views/home/show_home.water]
ul {
  posts.each do |post|
    li { a %|href="/posts/#{post.id}"|, post.title }   # text is escaped, attributes aren't
  end
}
```

```erb [src/views/posts/show_post.ecr]
<h1><%= h(post.title) %></h1>
<%= partial "posts/partials/post" %>
```

[Views](/guide/views)

## Sessions and cookies

```crystal
session.set :user_id, user.id
session.get?(:user_id, Int64)
session.clear

cookies.set :theme, "dark", expires_in: 365.days
cookies.get?(:theme)
cookies.encrypted.set :cart, cart.id.to_s
```

Signed links: `Runcobo::MessageVerifier`. [Cookies & Sessions](/guide/cookies)

## Errors

```crystal
rescue_from Blog::NotFound, with: not_found          # in a base action

rescue error : PQ::PQError                           # in one action
  raise error unless Blog::Store.unique_violation?(error)
  render_json({error: "already_taken"}, status_code: 409)
```

[Error Handling](/guide/errors)

## Translations

```crystal
I18n.t("comments.by", author: comment.author)
I18n.t("posts.comments", count: 3)
I18n.l_date(post.created_at, :short)                 # also l_time, l_number
I18n.with_locale("zh-CN") { ... }
```

[Translations](/guide/i18n)

## Jobs

```crystal
class Posts::NotifyAuthorJob < Blog::Job
  retry 5

  def perform(post_id : Int64)
  end
end

Posts::NotifyAuthorJob.enqueue(store, post_id: post.id)
Posts::NotifyAuthorJob.set(wait: 10.minutes).enqueue(store, post_id: post.id)
store.transaction { |tx| Posts::NotifyAuthorJob.enqueue(tx, post_id: post.id) }
```

[Background Jobs](/guide/jobs)

## Real-time

```crystal
stream do |events|                                   # in a get
  while events.wait(5.seconds)
    events.send "hello", event: "greeting"
  end
end

websocket do |socket|                                # in a ws
  socket.on_message { |message| socket.send message }
end
```

[Real-time](/guide/realtime)

## API document

```crystal
openapi :create_post do                              # below the action
  summary "Create a post"
  response 201, :create_post
end

openapi do                                           # in a contract
  field :title, desc: "Title", eg: "First post"
end

openapi do                                           # in a template
  partial "posts/partials/post"
  field :updated_at, Time
end
```

[OpenAPI](/guide/openapi)

## Server

```crystal [src/main.cr]
Blog::Store.open(ENV["DATABASE_URL"]) do |store|
  Runcobo.start(handlers: [
    Runcobo::LogHandler.new,
    Runcobo::CORSHandler.new(origins: ["https://app.example.com"]),
    Runcobo::ErrorHandler.new,
    Runcobo::StaticFiles.new("/assets", directory: "public"),
    Blog::RouteHandler.new(store),
    Runcobo::RouteNotFoundHandler.new,
  ] of HTTP::Handler)
end
```

`HOST`, `PORT`, `RUNCOBO_ENV=production`, `SESSION_SECRET`. [Server](/guide/server) · [Security](/guide/security) · [Deployment](/guide/deployment)

## Specs

```crystal
response = dispatch("POST", "/posts", %({"title":"Hi","body":"Yo"}), json_headers)
response.status_code.should eq(201)
TEST_STORE.count_posts.total.should eq(1)
```

[Testing](/guide/testing)
