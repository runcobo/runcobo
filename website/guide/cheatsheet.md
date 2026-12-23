---
description: Runcobo on one page — the commands, the files of an endpoint, contracts, responses, filters, SQL queries and templates.
outline: [2, 2]
---

# Cheat Sheet

Everything you use day to day, on one page. Each section links to its full guide.

## New project

```sh
crystal init app blog && cd blog
```

```yaml [shard.yml]
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.7
```

```sh
shards install                       # also builds bin/cobo
bin/cobo init                        # PostgreSQL; or --database mysql / sqlite / none
bin/cobo dev                         # prepare the database, serve, rebuild on save
```

See [Installation](/guide/installation).

## Commands

| Command | What it does |
| --- | --- |
| `bin/cobo dev` | Prepare the database, run the server, restart on changes |
| `bin/cobo routes` | Print the route table |
| `bin/cobo generate` | Turn `db/queries/*.sql` into typed methods |
| `bin/cobo db prepare` / `prepare test` | Create the database if missing, then migrate; seed a new development database |
| `bin/cobo db new create_posts` | Write a new migration named with the UTC time |
| `bin/cobo db migrate` | Apply pending migrations |
| `bin/cobo db status` | Applied, pending and missing migrations |
| `bin/cobo db rollback` | Undo the latest migration |
| `bin/cobo db seed` | Load sample data |
| `bin/cobo db console` | Open `psql`, `mysql` or `sqlite3` |
| `bin/cobo db verify` | Check every migration rolls back and replays cleanly |
| `bin/cobo test` | Run specs against the test database (`--prepare` to migrate first) |
| `bin/cobo console` | Crystal console with the app loaded |
| `bin/cobo runner FILE` | Run a script with the app loaded |
| `bin/cobo add openapi` / `bin/cobo openapi` | Turn on, then write, the OpenAPI document |
| `bin/cobo add queue` | Add the background job queue |
| `bin/cobo task list` / `task run NAME` | Project tasks from `runcobo.yml` |
| `bin/cobo db snapshot` | Write `db/schema.snapshot.sql`, for reading only |
| `bin/cobo add deploy` | Write deploy scripts for your own server |

Add `staging` or `production` to `db migrate`, `db rollback`, `db status`, `db seed`, `db console`, `console`, `runner FILE` and `task run NAME` to use `STAGING_DATABASE_URL` or `PRODUCTION_DATABASE_URL`, as in `bin/cobo console production`. See the [CLI reference](/cli/).

## An endpoint's files

```tree
src/
  actions/
    posts.cr                       # Posts: every endpoint of the area
  contracts/
    posts/
      create_post_contract.cr      # Posts::CreatePostContract, its input
  views/
    posts/
      create_post.jbuilder         # its JSON
      partials/
        post.jbuilder              # shared by the area's templates
```

`:create_post` in `Posts` is the action `Posts::CreatePost`; its contract and template are found by that name.

See [Project Structure](/guide/project-structure).

## Action

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)   # invalid → 422, the action stops
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201                # → create_post.jbuilder
  end
end
```

| Inside an action | Gives you |
| --- | --- |
| `validate(Contract)` | Typed input from path, query and body |
| `validate(Contract, strict: true)` | Same, but unknown fields fail with `unexpected_key` |
| `request`, `response`, `context` | `HTTP::Request`, `HTTP::Server::Response`, `HTTP::Server::Context` |
| `request.headers["X"]?` | A header, or `nil` |
| `request.url` | The full URL, query string included, with the scheme and host from trusted proxies |
| `response.headers["X"] = value` | A response header, set before rendering |
| `raw_body` | The body as a `String` |
| `upload(name)` / `uploads(name)` | One uploaded file / all of them |
| `request.request_id` | The request ID, also sent as `X-Request-Id` |
| `session`, `cookies` | The [session and cookies](#cookies-and-signed-tokens) |
| `h(value)` | The value escaped for HTML, for ECR |
| `store` | Your typed queries, from the base action |

See [Actions](/guide/actions).

## Routes

```crystal
get "/posts/:id", :show_post do      # also post, put, patch, delete, options, head
ws "/live", :watch_posts do          # WebSocket
```

```crystal [src/actions/cache/purge_cache.cr]
class Cache::PurgeCache < Blog::BaseAction   # an action as a class: several routes, or other methods
  route "PURGE", "/cache/:key"

  call do
    render_empty status_code: 204
  end
end
```

- No routes file: each action declares its own.
- `:id` arrives typed when the contract lists it: `required :id, Int64`.
- A `get` route doesn't answer `HEAD`; declare `head` if you need it.
- `GET /healthcheck` is built in.

See [Routing](/guide/routing).

## Contract

```crystal [src/contracts/posts/update_post_contract.cr]
class Posts::UpdatePostContract < RequestValidation::Contract
  schema do
    required :id, Int64, gt: 0                                    # path
    optional :title, String, filled: true, strip: true, max_size: 200
    optional :bio, String, nullable: true                         # null clears it
    optional :tags, Array(String), max_size: 5
    optional :sort, String, allowed_values: ["newest", "oldest"]
  end

  rule :title, :tags do |title, tags, errors|
    errors.add(:tags, :needs_title) if tags && !title
  end
end
```

| Declaration | Missing | `null` | Type |
| --- | --- | --- | --- |
| `required :age, Int32` | `missing` | `null_not_allowed` | `Int32` |
| `required :age, Int32, nullable: true` | `missing` | allowed | `Int32?` |
| `optional :age, Int32` | allowed | `null_not_allowed` | `Int32?` |
| `optional :age, Int32, nullable: true` | allowed | allowed | `Int32?` |

| Option | For |
| --- | --- |
| `filled: true` | Strings and arrays that can't be empty |
| `min_size:` `max_size:` `size:` | String length, array size |
| `gt:` `gteq:` `lt:` `lteq:` | Numbers |
| `allowed_values: [...]` | A fixed set of strings |
| `strip: true` | Ignore surrounding spaces while checking (the value is unchanged) |
| `allow_blank: true` | Skip the checks for `""` or `[]` |

- Types: `String`, `Int32`, `Int64`, `Float64`, `Bool`, `Array(T)`, another contract, `JSON::Any`.
- JSON is never coerced: `{"age": "42"}` fails with `invalid_type`. Query and form strings are converted, strictly.
- A field sent twice fails with `multiple_values`.
- `input.bio_present?` tells "not sent" from `null`.
- Nested: `required :shipping, AddressContract`, `required :items, Array(ItemContract)`.
- A rule runs only when its fields passed their checks. `errors.add(field, code, params)` for one field, `errors.base(code)` for the whole input.
- A contract that needs data takes it in `initialize`; pass `validate` an instance: `validate(CreateTransferContract.new(max_amount: limit))`.
- To change the error body, override `render_validation_errors(issues, *, status_code)` in your base action (see [I18n](#i18n) below).

Status codes: `422` invalid input, `400` unreadable body, `413` too large, `415` unsupported `Content-Type`. Each error has `source`, `path`, `code` and `params`. See [Request Contracts](/guide/contracts).

## Responses

| Call | Sends | Default status |
| --- | --- | --- |
| `render` | The action's template | 200 |
| `render :summary, layout: nil` | Another template, no layout | 200 |
| `render_json(value)` | JSON | 200 |
| `render_plain(text)` | Text | 200 |
| `render_body(body, content_type:)` | Any body | 200 |
| `render_file(path, content_type:)` | A file | 200 |
| `render_empty` | No body | 200 |
| `redirect(url)` | A redirect | 302 |

Each of them takes `status_code:`. Set headers with `response.headers` before rendering. See [Responses](/guide/responses).

## Filters

```crystal
abstract class Posts < Blog::BaseAction
  before load_locale                # every action below

  post "/posts", :create_post, before: authenticate do
    # ...
  end

  get "/posts/feed", :show_feed, skip: load_locale, after: [record_view, count_view] do
    # ...
  end

  private def authenticate          # usually in the base action
    unless valid_token?(request.headers["Authorization"]?)
      render_json({error: "unauthorized"}, status_code: 401)
      return byebye                 # stops the filters and the action
    end
  end
end
```

- Order: the base class's filters, the class's, then the action's `rate_limit:` and its own filters.
- A class's `before authenticate` therefore runs ahead of an action's `rate_limit:`, and the requests it refuses aren't counted.
- Lines at the top of the class must come above the actions; below one is a compile error.
- Compare secrets in constant time, as the blog's `authenticate` does; see [Filters](/guide/filters#halting-a-request).

## SQL queries

```sql [db/queries/posts.sql]
-- name: GetPost :one
SELECT id, title, body, created_at, updated_at FROM posts WHERE id = sqlc.arg(id);

-- name: ListPosts :many
SELECT id, title, body, created_at FROM posts ORDER BY id DESC
LIMIT sqlc.arg(row_limit) OFFSET sqlc.arg(row_offset)::bigint;

-- name: DeletePost :execrows
DELETE FROM posts WHERE id = sqlc.arg(id);
```

| Annotation | Methods after `bin/cobo generate` |
| --- | --- |
| `:one` | `get_post(id:)` raises if no row; `get_post?(id:)` returns `nil` |
| `:many` | `list_posts(...)` returns an `Array`; with a block, yields row by row |
| `:execrows` | `delete_post(id:)` returns the affected row count |
| `:exec` | Runs the statement |

```crystal
if post = store.get_post?(id: input.id)
  render
else
  not_found "post"   # a helper the blog defines in its BaseAction
end

store.transaction do |tx|   # commits at the end, rolls back on raise
  tx.create_post(title: "A", body: "B")
end
```

- `sqlc.narg(name)` for a parameter that may be `NULL`.
- Never edit `src/persistence/generated/`; change the SQL and regenerate.
- Load related rows for a whole page in one query (`WHERE post_id = ANY(...)`), then `group_by`; see [Avoiding N+1 Queries](/guide/n-plus-one).

See [Database Access](/guide/database) and [Query Recipes](/guide/query-recipes).

## Migrations

```sql [db/migrations/20261204093547_create_comments.sql]
-- migrate:up
CREATE TABLE comments (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  post_id bigint NOT NULL REFERENCES posts (id) ON DELETE CASCADE,
  body text NOT NULL
);

-- migrate:down
DROP TABLE comments;
```

Create one with `bin/cobo db new description`, which names it `YYYYMMDDHHMMSS_description.sql` with the current UTC time, and never change one that's been applied. See [Migrations](/cli/database).

## Templates

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

```crystal [src/views/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
```

- Templates see the local variables of the action, and are compiled into the binary.
- `.jbuilder` renders JSON; `.ecr` and `.water` render HTML.
- A missing template, partial or local is a compile error.

```crystal [src/views/home/show_home.water]
h1 I18n.t("home.heading")
ul {
  posts.each do |post|
    li { a %|href="/posts/#{post.id}"|, post.title }   # text is escaped, attributes are not
  }
end
```

```erb [src/views/posts/list_posts.ecr]
<% posts.each do |post| %>
  <%= partial "posts/partials/post" %>
<% end %>
```

```erb [src/views/posts/partials/post.ecr]
<article><h2><%= h(post.title) %></h2></article>
```

```crystal
render engine: :ecr                              # or Runcobo.views "src/views", engine: :ecr
layout "api"                                     # on a base action: src/views/layouts/api.jbuilder
layout nil                                       # none for this action and its subclasses
render engine: :water, layout: "application"     # per call
```

A layout calls `yield_content` where the page goes. An ECR partial is compiled in place, so it sees the template's variables and takes no locals; ECR prints values as they are, so wrap user input in `h(...)`. See [Views](/guide/views).

## I18n

```crystal [src/app.cr]
Runcobo.i18n(default: :en, available: [:en, :"zh-CN"], fallbacks: {"zh-CN": "en"})
```

```yaml [config/locales/app.en.yml]
en:
  posts:
    comments:
      zero: "No comments yet"
      one: "%{count} comment"
      other: "%{count} comments"
  comments:
    by: "By %{author}"
```

```crystal
I18n.t("comments.by", author: comment.author)   # full keys, named arguments
I18n.t("posts.comments", count: 3)              # picks the plural form
I18n.l_date(post.created_at, :short)            # also l_time, l_number, time_ago_in_words
I18n.with_locale("zh-CN") { ... }               # for workers, mailers, spawned fibers

# in a before filter on the base action
I18n.locale = request.preferred_locale(I18n.available_locales, default: I18n.default_locale)
response.headers["Content-Language"] = I18n.locale
response.headers.add("Vary", "Accept-Language")
```

- A missing key, a key missing from one locale, a missing plural form or a wrong argument is a compile error.
- Keys are full string literals. Map a value known only at run time to a key with `case`.
- Every request starts in the default locale; the locale belongs to the request's fiber.
- Date and number formats live in `config/locales/rosetta.<locale>.yml`.
- Use `I18n` and `Runcobo.i18n` only; the crystal-i18n shard can't be used alongside.

See [Translations (I18n)](/guide/i18n).

## Background jobs

```yaml [shard.yml]
dependencies:
  slate:
    github: runcobo/slate
    version: ~> 0.4.0
```

```sh
shards install && bin/cobo add queue && bin/cobo db migrate
```

```crystal [src/app.cr]
require "slate"   # after the database driver
```

```crystal [src/jobs/notify_author_job.cr]
class Posts::NotifyAuthorJob < Blog::Job   # from bin/cobo add queue: gives the job `store`
  queue :mail                 # default: default
  priority 0                  # lower runs first
  retry 5                     # default 3, backoff from 15 s doubling to 1 h
  discard_on ArgumentError     # drop without retrying

  def perform(post_id : Int64, comment_id : Int64, digest : Bool = false)
    # ... retry_job(30.seconds, "reason") reruns it later; check `attempt` to stop
  end
end
```

```crystal
Posts::NotifyAuthorJob.enqueue(store, post_id: post.id, comment_id: comment.id)
Posts::NotifyAuthorJob.set(wait: 10.minutes, queue: :digests).enqueue(store, post_id: 1, comment_id: 2)
Posts::NotifyAuthorJob.enqueue_all(store) { |bulk| comments.each { |c| bulk.add(post_id: 1, comment_id: c.id) } }

store.transaction do |tx|                      # stored only if the transaction commits
  comment = tx.create_comment(post_id: post.id, body: input.body)
  Posts::NotifyAuthorJob.enqueue(tx, post_id: post.id, comment_id: comment.id)
end
```

```crystal [src/worker.cr]
Blog::Store.open(ENV["DATABASE_URL"]) do |store|
  Slate.run(store, worker: Blog::Worker.new(store), concurrency: 10,
    queues: [:critical, :default, :*], listen_url: ENV["DATABASE_URL"]) do |setup|
    setup.group "reports", concurrency: 1, queues: [:reports]
  end
end
```

| Topic | Detail |
| --- | --- |
| Storage | Tables in your own database: PostgreSQL, MySQL 8 or SQLite. No Redis |
| Arguments | The `perform` parameters, typed and checked at compile time |
| Other settings | `retry_on Error, attempts:, wait:`, `job_name "Old::Name"` for renamed classes |
| Recurring | `setup.recurring "digest", Digests::SendJob, cron: "0 8 * * *", timezone: "Asia/Shanghai"` (or `every: 10.minutes`) in the `Slate.run` block |
| Unique | `unique` (all arguments) or `unique key: ->(user_id : Int64) { "user:#{user_id}" }`; a duplicate returns the waiting job |
| Batches | `Slate::Batch.create(store, on_success: X.prepare(...), on_complete:, on_death:)` with a block that enqueues the jobs |
| Inside `perform` | `store`, `attempt`, `job_id`, `queue_name`, `enqueued_at` |
| Request context | A job's log lines carry the `request_id` of the request that enqueued it, and the files `bin/cobo add queue` writes run it in that request's `I18n.locale` |
| Queue order | A list is strict, `:*` means every other queue; a hash like `{critical: 6, default: 1}` is weighted |
| Dependencies | A `Slate::Worker` with `build_job`, `around_perform`, `on_failed`, `on_shutdown` |
| Overrides | `SLATE_CONCURRENCY`, `SLATE_QUEUES`, `SLATE_POLL_INTERVAL` |
| Run | `bin/cobo runner src/worker.cr` locally; `WORKERS` in `deploy/config.sh` on a server |
| Inspect | `bin/worker status`, `failed`, `retry ID...`, `discard ID...`, `prune --older-than 7d`, `batches` |
| Dashboard | `/jobs`, mounted in `src/main.cr` by `bin/cobo add queue`; set `SLATE_WEB_USER` and `SLATE_WEB_PASSWORD` |
| In the web process | `Slate.runner(store, concurrency: 3, trap_signals: false)`, then `start` and `shutdown` |
| Specs | `require "slate/testing"`, then `Slate::Testing.capture` and `perform_enqueued` |

- Jobs run at least once: after a crash a running job runs again, so make a second run harmless.
- A job that computes for long without IO should call `Fiber.yield` now and then. There's no per-job timeout; put timeouts on the job's IO.
- Job classes can't be `private`.

See [Background Jobs](/guide/jobs) and the [Slate README](https://github.com/runcobo/slate#readme).

## Pagination

```crystal
pagination = Runcobo::Pagination.new(input.page, input.per_page)   # defaults: page 1, 20 per page
posts = store.list_posts(row_limit: pagination.per_page, row_offset: pagination.offset)

cursor = Runcobo::CursorPagination.new(input.cursor, input.per_page)   # by cursor, no OFFSET
posts = store.list_posts_by_cursor(after_id: cursor.get?(:id, Int64), row_limit: cursor.per_page)
next_cursor = cursor.next(posts) { |post| {id: post.id} }
```

See [Pagination](/guide/pagination).

## OpenAPI

```crystal
openapi :create_post do             # below the action of that name
  summary "Create a post"
  response 201, :create_post
  response 401, desc: "Missing or wrong admin token"
end

openapi do                          # in a contract: no types, they come from schema
  field :title, desc: "Title", eg: "First post"
end

openapi do                          # in a template: declare the types
  partial "posts/partials/post"
  field :updated_at, Time
end
```

`bin/cobo openapi` writes the document; Swagger UI is at `/docs` while OpenAPI is on. See [OpenAPI Documents](/guide/openapi).

## Cookies and signed tokens

```crystal [src/app.cr]
module Blog
  RESET_LINKS = Runcobo::MessageVerifier.new(ENV["SESSION_SECRET"])
end
```

```crystal
session.set :user_id, user.id                       # sign in
session.get?(:user_id, Int64)                       # => Int64?
session.clear                                       # sign out

cookies.set :theme, "dark", expires_in: 365.days
cookies.get?(:theme)                                # "dark", or nil
cookies.encrypted.set :cart, cart.id.to_s

token = Blog::RESET_LINKS.generate(user.id.to_s, purpose: "password_reset", expires_in: 30.minutes)
Blog::RESET_LINKS.verify?(input.token, purpose: "password_reset")   # the value, or nil
```

`Runcobo::MessageEncryptor` also hides the value. Make a secret with `crystal eval 'puts Random::Secure.urlsafe_base64(48)'`. See [Cookies & Sessions](/guide/cookies).

## Security

| Concern | What to write |
| --- | --- |
| CORS (Cross-Origin Resource Sharing) | `Runcobo::CORSHandler.new(origins: ["https://app.example.com"])` in the handlers |
| CSRF (Cross-Site Request Forgery) | Automatic for `session` on non-GET requests (`Sec-Fetch-Site`, then `Origin`); otherwise check `Origin` in a `before` filter |
| Behind a proxy | `Runcobo.start(proxy_config: Runcobo::ProxyConfig.new(trusted_proxies: ["10.0.0.0/8"]))`, then `request.remote_ip` |
| Headers | Set `X-Content-Type-Options`, `Referrer-Policy`, `X-Frame-Options` in a `before` filter |
| HTML | Text in Water is escaped; escape Water attribute values with `HTML.escape`, and ECR values with `h(...)` |
| SQL | Parameters only, through `sqlc.arg` |
| Secrets | `Crypto::Subtle.constant_time_compare` to compare them |

See [Security](/guide/security) and [Proxies](/guide/proxies).

## Server

```crystal [src/main.cr]
Blog::Store.open(ENV["DATABASE_URL"]) do |store|
  Runcobo.start(handlers: [
    Runcobo::LogHandler.new,
    Runcobo::ErrorHandler.new,      # unhandled exception → 500
    Blog::RouteHandler.new(store),  # puts the store on each request
    Runcobo::RouteNotFoundHandler.new,
  ] of HTTP::Handler)
end
```

Add to the list as needed: `Runcobo::CORSHandler`, `Runcobo::StaticFiles.new("/assets", directory: "public")`, Crystal's `HTTP::CompressHandler`, or your own `HTTP::Handler` that calls `call_next(context)`.

| Need | How |
| --- | --- |
| Host and port | `Runcobo.start(host: "127.0.0.1", port: 8080)`, or `HOST` and `PORT` |
| A dependency on every request | A `property!` on `HTTP::Server::Context`, set in your `RouteHandler#build_action`, read through a method on the base action |
| A known exception as a `403`, `404` or `409` | `rescue_from Blog::Forbidden, with: forbidden` in a base action |
| A rate limit | `rate_limit: {to: 10, within: 1.minute}` on an action, or `rate_limit to: 10, within: 1.minute` at the top of the class; `by:` and `name:` for more |
| Stop calling a failing service | `Runcobo::CircuitBreaker.new("payments", failures: 5, cool_down: 30.seconds).call { ... }`; `rescue_from Runcobo::CircuitBreaker::Open` |
| A custom `500` body | `Runcobo::ErrorHandler.new { \|context, error\| ... }` |
| A custom `404` body | `Runcobo::RouteNotFoundHandler.new { \|context\| ... }` |
| Query logs | `Blog::Store.open(url, observer: Runcobo::QueryLog.observer(Blog::Store))` |
| Log levels | `Log.setup_from_env`, then `LOG_LEVEL=WARN` |

Respond to expected errors yourself, such as a `409` for a unique violation, or map an exception many actions raise with `rescue_from`; re-raise the rest. See [Server & Middleware](/guide/server), [Error Handling](/guide/errors) and [Logging](/guide/logging).

## Real-time and uploads

```crystal
stream do |events|                   # server-sent events, in a get action
  events.send "hello", event: "greeting"
end

websocket do |socket|                # in a ws action
  # ...
end

file = upload("avatar")              # exactly one file, or a 422
```

See [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

## Configuration and deployment

```yaml [runcobo.yml]
name: blog
database_prefix: blog
seed_command: [crystal, run, src/seed.cr]
development_environment:
  PORT: "3000"
secret_environment: SESSION_SECRET
tasks:
  reindex:
    description: Rebuild the search index
    command: [crystal, run, src/jobs/reindex.cr, --]
```

```sh
bin/cobo add deploy             # systemd; --docker for containers
crystal build src/main.cr --release --no-debug -o bin/server
bin/cobo db migrate production --wait --migration-lock-timeout 2m   # uses PRODUCTION_DATABASE_URL
DATABASE_URL=... PORT=8080 ./bin/server
```

Templates and queries are compiled in, so the running server is one file and needs neither `cobo` nor sqlc; only the migrate step runs `cobo`. See [Configuration](/cli/configuration) and [Deployment](/guide/deployment).

## Testing

```crystal [spec/posts_spec.cr]
response = dispatch("POST", "/posts", %({"title":"Hi","body":"Yo"}), json_headers)
response.status_code.should eq 201
```

`dispatch` comes from the `spec/spec_helper.cr` that `cobo init` writes. Run `bin/cobo test`. See [Testing](/guide/testing).
