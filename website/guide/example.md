---
description: A complete Runcobo application, file by file — a blog with posts, comments, authentication, JSON and HTML views, migrations and specs.
---

# Example: A Complete Blog

This page walks through [`examples/blog`](https://github.com/runcobo/runcobo/tree/main/examples/blog), a small but complete application in the Runcobo repository. It has posts and comments, a token-protected admin API, a paginated JSON API, an HTML home page and specs for all of it. The key files are shown below, in the order you'd write them; the rest are [in the repository](https://github.com/runcobo/runcobo/tree/main/examples/blog).

You'll see:

- [migrations](#_2-the-tables) and [named SQL queries](#_3-the-queries) turned into typed Crystal methods,
- a [base action](#_4-the-base-action) that gives every action the store,
- [contracts](#_6-reading-a-post) that validate path, query and body input,
- [a filter](#_7-protecting-writes) that protects the write endpoints,
- [JSON templates and partials](#_5-listing-posts), and an [HTML page with a layout](#_9-the-html-home-page),
- how to [avoid N+1 queries](#_5-listing-posts) and [escape HTML](#_9-the-html-home-page),
- [specs](#_10-specs) that run against a real database.

## Run it first

You need Crystal, [sqlc](https://docs.sqlc.dev/en/latest/overview/install.html) 1.31.1 and PostgreSQL on `127.0.0.1:5432` with a `postgres` user.

```sh
git clone https://github.com/runcobo/runcobo.git
cd runcobo/examples/blog
shards install
bin/cobo test --prepare      # 18 examples, 0 failures
BLOG_ADMIN_TOKEN=secret bin/cobo dev
```

`cobo dev` creates `blog_development`, applies the migrations, runs the seed script (only this first time, when it creates the database) and starts the server. Open [http://localhost:3000](http://localhost:3000):

```sh
curl localhost:3000/posts
curl -X POST localhost:3000/posts \
  -H 'Authorization: Bearer secret' -H 'Content-Type: application/json' \
  -d '{"title":"Hello","body":"My first post"}'
curl -X POST localhost:3000/posts/1/comments \
  -H 'Content-Type: application/json' -d '{"author":"Ada","body":"Nice post"}'
```

## 1. The project

The blog started like every Runcobo project — see [Installation](/guide/installation):

```sh
crystal init app blog
cd blog
# add runcobo to shard.yml
shards install
bin/cobo init        # PostgreSQL
```

The finished application:

```tree
examples/blog/
  config/
    locales/                    # English and Chinese text for the home page
  db/
    migrations/
      20261204093012_create_posts.sql
      20261204093547_create_comments.sql
    queries/
      posts.sql
      comments.sql
  src/
    app.cr
    main.cr
    seed.cr                     # Sample data for development
    actions/
      base_action.cr            # Blog::BaseAction
      home.cr                   # GET /           (HTML)
      posts.cr                  # The five /posts endpoints
      comments.cr               # POST /posts/:post_id/comments
    contracts/
      posts/
        list_posts_contract.cr  # One for each endpoint with input
        ...
      comments/
        create_comment_contract.cr
    views/
      home/
        show_home.water
      posts/
        list_posts.jbuilder
        ...
        partials/
          post.jbuilder
      comments/
        create_comment.jbuilder
        partials/
          comment.jbuilder
      layouts/
        application.water
    web/
      handlers.cr
    persistence/
      generated/
        queries.cr              # Written by cobo generate
  spec/
  runcobo.yml
  sqlc.yaml
```

`src/app.cr` loads everything in dependency order. The base action comes first, because every action inherits from it, and contracts come after the actions they belong to:

```crystal [src/app.cr]
require "runcobo"
require "pg"
require "./persistence/generated/queries"

Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])

require "./actions/base_action"
require "./web/handlers"
require "./actions/**"
require "./contracts/**"
```

## 2. The tables

Each migration is plain SQL, applied by `bin/cobo db migrate` (and automatically by `cobo dev` and `cobo test --prepare`):

```sql [db/migrations/20261204093012_create_posts.sql]
-- migrate:up
CREATE TABLE posts (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  title text NOT NULL,
  body text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- migrate:down
DROP TABLE posts;
```

```sql [db/migrations/20261204093547_create_comments.sql]
-- migrate:up
CREATE TABLE comments (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  post_id bigint NOT NULL REFERENCES posts (id) ON DELETE CASCADE,
  author text NOT NULL,
  body text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX comments_post_id_index ON comments (post_id);

-- migrate:down
DROP TABLE comments;
```

`ON DELETE CASCADE` deletes a post's comments with it, and the index keeps "comments of this post" fast.

## 3. The queries

Every database call is a named SQL query. `bin/cobo generate` reads them together with the migrations and writes a typed method for each one into `src/persistence/generated/queries.cr` — see [Database Access](/guide/database).

```sql [db/queries/posts.sql]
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
```

```sql [db/queries/comments.sql]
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
```

A few of these are worth a closer look:

- `UpdatePost` changes only the fields the client sent — see [Partial updates](/guide/query-recipes#partial-updates).
- `DeletePost :execrows` returns the number of deleted rows, so the action can answer `404` when it's `0`.
- `CreateComment` inserts only if the post exists. A missing post gives no row — `nil` from `create_comment?` — instead of a foreign-key error.

The generated methods are typed from the schema: `store.get_post?(id: Int64)` returns a `GetPostRow?` whose `title` is a `String` and whose `created_at` is a `Time`.

## 4. The base action

Every action inherits from `Blog::BaseAction`, which gives it the store, the reader's locale and a shared `404` helper:

```crystal [src/actions/base_action.cr]
abstract class Blog::BaseAction < ::BaseAction
  before set_locale

  protected def store : Blog::Store::Queries
    context.blog_store
  end

  # Every request starts in the default locale; pick the reader's from the
  # Accept-Language header.
  private def set_locale
    I18n.locale = request.preferred_locale(I18n.available_locales, default: I18n.default_locale)
    response.headers["Content-Language"] = I18n.locale
    response.headers.add("Vary", "Accept-Language")
  end

  # `authenticate` goes here; see "Protecting writes" below.

  private def not_found(resource : String)
    render_json({error: "#{resource}_not_found"}, status_code: 404)
  end
end
```

`set_locale` is a `before` [filter](/guide/filters), so it runs for every request: it picks the reader's locale from the `Accept-Language` header and reports it in `Content-Language` — see [Translations](/guide/i18n).

`store` returns the typed queries. `src/main.cr` opens the database once, at startup, and hands the store to the route handler:

```crystal [src/main.cr]
require "./app"

Blog::Store.open(ENV["DATABASE_URL"], observer: Runcobo::QueryLog.observer(Blog::Store)) do |store|
  Runcobo.start(handlers: [
    Runcobo::LogHandler.new,
    Runcobo::ErrorHandler.new,
    Blog::RouteHandler.new(store),
    Runcobo::RouteNotFoundHandler.new,
  ] of HTTP::Handler)
end
```

[`src/web/handlers.cr`](https://github.com/runcobo/runcobo/blob/main/examples/blog/src/web/handlers.cr) defines `Blog::RouteHandler`, which puts the store on each request's context, where `store` reads it — see [Dependency injection](/guide/server#dependency-injection). `Runcobo::QueryLog.observer` adds each request's query count to the access log — see [Logging](/guide/logging#database-queries).

## 5. Listing posts

The post endpoints are one class, `Posts`, shown here one at a time. `GET /posts` returns one page of posts, each with its comments:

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
    # One query for the comments of every post on the page, not one per post.
    comments = store.list_comments_for_posts(post_ids: posts.map(&.id.as(Int64?))).group_by(&.post_id)
    render
  end
end
```

```crystal [src/views/posts/list_posts.jbuilder]
json.array!("posts", posts) do |json, post|
  json.partial! "posts/partials/post", post: post
  json.array!("comments", comments[post.id]? || [] of Blog::Store::ListCommentsForPostsRow) do |json, comment|
    json.partial! "comments/partials/comment", comment: comment
  end
end
json.meta do |json|
  json.page pagination.page
  json.per_page pagination.per_page
  json.total total
end
```

```crystal [src/views/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

Loading each post's comments inside the loop would run one query per post — the [N+1 problem](/guide/n-plus-one). Instead, `list_comments_for_posts` loads the comments of the whole page in **one** query, and `group_by` hands each post its own. However many posts the page shows, the action runs three queries. A spec [checks exactly that](#_10-specs).

crsql generates `post_ids : Array(Int64?)` for the `::bigint[]` parameter, and Crystal arrays are invariant — an `Array(Int64)` isn't an `Array(Int64?)` — so `.as(Int64?)` builds the array with the element type the method expects.

`?per_page=500` is rejected with a `422`, because the contract allows at most `100`. `pagination.offset` is an `Int64`, matching the `::bigint` cast in `ListPosts`, so a large `?page=` can't overflow it.

## 6. Reading a post

```crystal [src/contracts/posts/show_post_contract.cr]
class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
```

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)
    if post = store.get_post?(id: input.id)
      comments = store.list_comments_for_post(post_id: post.id)
      render
    else
      not_found "post"
    end
  end
end
```

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

`/posts/abc` never reaches the query: the contract rejects `abc` as an `Int64` with a `422`.

## 7. Protecting writes

Creating, changing and deleting posts needs an admin token. Those actions ask for it with `before: authenticate`, a [filter](/guide/filters) defined in the base action:

```crystal [src/actions/base_action.cr]
require "crypto/subtle"

abstract class Blog::BaseAction < ::BaseAction
  # For actions that change posts: `before: authenticate`. They require
  # `Authorization: Bearer <token>`, where the token is the BLOG_ADMIN_TOKEN
  # environment variable.
  private def authenticate
    expected = ENV["BLOG_ADMIN_TOKEN"]?
    given = request.headers["Authorization"]?.try(&.lchop?("Bearer "))
    # Fail closed when no token is configured, and compare in constant time.
    unless expected && !expected.empty? && given && Crypto::Subtle.constant_time_compare(given, expected)
      render_json({error: "unauthorized"}, status_code: 401)
      return byebye
    end
  end
end
```

- The filter runs **before** the body is read, so an unauthenticated request is rejected without parsing anything.
- Returning `byebye` stops the request: the action never runs.
- Without `BLOG_ADMIN_TOKEN`, every write is refused rather than allowed.
- `Crypto::Subtle.constant_time_compare` doesn't leak how much of the token was right through timing.

See [Security](/guide/security) for more.

## 8. Creating, updating and deleting

```crystal [src/contracts/posts/create_post_contract.cr]
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
  end
end
```

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

`strip: true` makes `"   "` fail the `filled` check, but [it doesn't change the value](/guide/contracts#constraints), so the action strips the title before saving it.

`PATCH` keeps the fields the client didn't send. The contract's `<field>_present?` methods tell the query which ones to change:

```crystal [src/contracts/posts/update_post_contract.cr]
class Posts::UpdatePostContract < RequestValidation::Contract
  schema do
    required :id, Int64                                               # from the path
    optional :title, String, filled: true, strip: true, max_size: 200 # from the body
    optional :body, String, filled: true, max_size: 20_000
  end
end
```

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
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
end
```

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  delete "/posts/:id", :delete_post, before: authenticate do
    input = validate(DeletePostContract)
    if store.delete_post(id: input.id) > 0
      render_empty status_code: 204
    else
      not_found "post"
    end
  end
end
```

Comments are open to everyone, so `:create_comment` has no `before: authenticate`. Its contract reads `post_id` from the path and the rest from the body:

```crystal [src/contracts/comments/create_comment_contract.cr]
class Comments::CreateCommentContract < RequestValidation::Contract
  schema do
    required :post_id, Int64 # from the path
    required :author, String, filled: true, strip: true, max_size: 100
    required :body, String, filled: true, max_size: 2_000
  end
end
```

```crystal [src/actions/comments.cr]
abstract class Comments < Blog::BaseAction
  # Anyone can comment; only the admin token can change posts.
  post "/posts/:post_id/comments", :create_comment do
    input = validate(CreateCommentContract)
    if comment = store.create_comment?(post_id: input.post_id, author: input.author.strip, body: input.body)
      render status_code: 201
    else
      not_found "post"
    end
  end
end
```

## 9. The HTML home page

`GET /` renders HTML with [Water](/guide/views#water) inside a layout:

```crystal [src/actions/home.cr]
abstract class Home < Blog::BaseAction
  get "/", :show_home do
    posts = store.list_recent_posts_with_comment_counts(row_limit: 20)
    render engine: :water, layout: "application"
  end
end
```

```crystal [src/views/home/show_home.water]
h1 I18n.t("home.heading")
if posts.empty?
  para I18n.t("home.empty")
else
  ul {
    posts.each do |post|
      li {
        # Only the numeric id goes into the attribute; text content is escaped.
        a %|href="/posts/#{post.id}"|, post.title
        br
        small "#{I18n.l_date(post.created_at)} · #{I18n.t("home.comments", count: post.comments_count)}"
      }
    end
  }
end
```

```crystal [src/views/layouts/application.water]
Water.new do
  doctype
  html %|lang="#{I18n.locale}"| {
    head {
      meta %|charset="utf-8"|
      meta %|name="viewport" content="width=device-width, initial-scale=1"|
      title I18n.t("layouts.title")
      style %q{ /* ... */ }
    }
    body {
      yield_content
    }
  }
end
```

- The page speaks the reader's language: its text comes from `config/locales/app.en.yml` and `app.zh-CN.yml`, `I18n.t("home.comments", count: ...)` picks "1 comment" or "2 comments" (and "2 条评论" in Chinese), and the date is formatted for the language — see [Translations](/guide/i18n).
- The comment counts come from one `LEFT JOIN ... GROUP BY` query, so the page costs one query however many posts it lists.
- A post titled `<script>alert(1)</script>` is shown as text: Water escapes tag content. Attributes are written as you give them, so only the numeric `id` goes into `href` — see [Escaping HTML](/guide/security#escaping-html).

## 10. Specs

`spec/spec_helper.cr` opens the test database, empties the tables before each example and adds a few helpers. `dispatch` runs a request through the app in memory:

```crystal [spec/spec_helper.cr]
require "spec"
# Before the application loads, so it sees the test environment even when the
# specs run through `crystal spec` instead of `bin/cobo test`.
ENV["RUNCOBO_ENV"] ||= "test"
require "../src/app"

ENV["BLOG_ADMIN_TOKEN"] = "test-token"

TEST_DB    = DB.open(ENV["DATABASE_URL"])
TEST_STORE = Blog::Store::Queries.new(TEST_DB)

# Start every example from empty tables.
Spec.before_each do
  TEST_DB.exec "TRUNCATE posts, comments RESTART IDENTITY CASCADE"
end

def dispatch(method : String, path : String, body : String? = nil, headers = HTTP::Headers.new,
             handler : HTTP::Handler = Blog::RouteHandler.new(TEST_STORE)) : HTTP::Client::Response
  request = HTTP::Request.new(method, path, headers, body)
  io = IO::Memory.new
  response = HTTP::Server::Response.new(io)
  handler.call(HTTP::Server::Context.new(request, response))
  response.close
  HTTP::Client::Response.from_io(io.rewind)
end

def json_headers
  HTTP::Headers{"Content-Type" => "application/json"}
end

def admin_headers
  HTTP::Headers{"Content-Type" => "application/json", "Authorization" => "Bearer test-token"}
end

def json(response : HTTP::Client::Response) : JSON::Any
  JSON.parse(response.body)
end
```

Specs exercise the app over HTTP, the way clients use it. From `spec/posts_spec.cr`:

```crystal [spec/posts_spec.cr]
describe "POST /posts" do
  it "requires the admin token" do
    dispatch("POST", "/posts", %({"title":"Hello","body":"World"}), json_headers).status_code.should eq(401)
    wrong = HTTP::Headers{"Content-Type" => "application/json", "Authorization" => "Bearer nope"}
    dispatch("POST", "/posts", %({"title":"Hello","body":"World"}), wrong).status_code.should eq(401)
    TEST_STORE.count_posts.total.should eq(0)
  end

  it "reports every invalid field" do
    response = dispatch("POST", "/posts", %({"title":""}), admin_headers)

    response.status_code.should eq(422)
    json(response)["errors"].as_a.map(&.["path"][0].as_s).sort.should eq(["body", "title"])
  end
end
```

The generated store can report every query it runs, which turns "no N+1" into a test:

```crystal [spec/posts_spec.cr]
it "loads the comments of a page with a fixed number of queries" do
  3.times { |i| TEST_STORE.create_comment?(post_id: TEST_STORE.create_post(title: "P#{i}", body: "b").id, author: "A", body: "c") }
  queries = [] of String
  store = TEST_STORE.with_observer(->(event : Blog::Store::QueryEvent) { queries << event.query_name; nil })

  dispatch("GET", "/posts", handler: Blog::RouteHandler.new(store)).status_code.should eq(200)

  queries.should eq(["ListPosts", "CountPosts", "ListCommentsForPosts"])
end
```

Run them with:

```sh
bin/cobo test --prepare   # first time: create and migrate blog_test
bin/cobo test
```

## 11. Seed data

`runcobo.yml` points `seed_command` at a script, which `cobo dev` runs after creating the database and migrating it, and `bin/cobo db seed` runs on demand:

```yaml [runcobo.yml]
name: blog
database_prefix: blog   # databases: blog_development, blog_test
seed_command: [crystal, run, src/seed.cr]
```

```crystal [src/seed.cr]
require "./app"

# Sample data for development, run by `bin/cobo db seed`, and by `bin/cobo dev` or `bin/cobo db prepare` when they create the database.
Blog::Store.open(ENV["DATABASE_URL"]) do |store|
  if store.count_posts.total.zero?
    welcome = store.create_post(title: "Welcome to the blog", body: "This post was created by src/seed.cr.")
    store.create_comment?(post_id: welcome.id, author: "Ada", body: "First!")
    store.create_post(title: "Second post", body: "Runcobo checks input and templates at compile time.")
  end
end
```

## Where to go next

- Ship it: [Deployment](/guide/deployment)
- Every option for input: [Request Contracts](/guide/contracts)
- More query patterns: [Query Recipes](/guide/query-recipes)
- Harden it: [Security](/guide/security)
