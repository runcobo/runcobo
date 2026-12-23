---
description: Build a complete blog with Runcobo, step by step — tables, typed queries, a JSON API, a protected admin side, an HTML page and specs.
---

# Tutorial: A Blog

You'll build a blog with posts and comments: a JSON API, a token for the admin, an HTML home page and specs. Do the steps in order, and the app runs after each one.

The finished code is [`examples/blog`](https://github.com/runcobo/runcobo/tree/main/examples/blog) in the Runcobo repository. It's compiled and tested with every change to the framework, so if something here doesn't work, compare your files with it.

::: details Run the finished blog instead
You need Crystal, [sqlc](https://docs.sqlc.dev/en/latest/overview/install.html) 1.31.1, and PostgreSQL on `127.0.0.1:5432` with a `postgres` user.

```sh
git clone https://github.com/runcobo/runcobo.git
cd runcobo/examples/blog
shards install
bin/cobo test --prepare      # 18 examples, 0 failures
BLOG_ADMIN_TOKEN=secret bin/cobo dev
```
:::

## 1. Create the project

You need Crystal, sqlc and PostgreSQL ([details](/guide/installation#what-you-need)).

```sh
crystal init app blog
cd blog
```

```yaml [shard.yml]
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.7
```

```sh
shards install
bin/cobo init        # PostgreSQL
bin/cobo dev
```

`cobo dev` creates a database, `blog_development`, and serves the welcome page at [http://localhost:3000](http://localhost:3000). Leave it running.

## 2. Create the posts table

Migrations are SQL. This writes an empty one, named with the current time:

```sh
bin/cobo db new create_posts
```

Fill in both halves, the way forward and the way back:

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

```sh
bin/cobo db migrate
```

## 3. Write the queries

Each query has a name and says what it returns: `:one` row or `:many`.

```sql [db/queries/posts.sql]
-- name: CreatePost :one
INSERT INTO posts (title, body) VALUES (sqlc.arg(title), sqlc.arg(body))
RETURNING id, title, body, created_at, updated_at;

-- name: GetPost :one
SELECT id, title, body, created_at, updated_at FROM posts WHERE id = sqlc.arg(id);

-- name: ListPosts :many
SELECT id, title, body, created_at FROM posts
ORDER BY id DESC
LIMIT sqlc.arg(row_limit) OFFSET sqlc.arg(row_offset)::bigint;

-- name: CountPosts :one
SELECT count(*) AS total FROM posts;
```

```sh
bin/cobo generate
```

You now have a typed method for each: `store.create_post(title:, body:)`, `store.get_post?(id:)` and so on. Their arguments and results come from your table, so a post's `title` is a `String` and its `created_at` a `Time`. A misspelled column would have failed right here.

## 4. Create and read posts

This step has several files that need each other, so `cobo dev` reports errors until the last one is saved.

Say what a new post needs, and what identifies one:

```crystal [src/contracts/posts/create_post_contract.cr]
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
  end
end
```

```crystal [src/contracts/posts/show_post_contract.cr]
class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
```

Every action inherits from `Blog::BaseAction`, which already has `store`. Add a helper for missing records:

```crystal [src/actions/base_action.cr]
abstract class Blog::BaseAction < ::BaseAction
  protected def store : Blog::Store::Queries
    context.blog_store
  end

  private def not_found(resource : String)
    render_json({error: "#{resource}_not_found"}, status_code: 404)
  end
end
```

Now the endpoints:

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)
    if post = store.get_post?(id: input.id)
      render
    else
      not_found "post"
    end
  end

  post "/posts", :create_post do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

`strip: true` in the contract makes a title of only spaces count as empty. It [doesn't change the value](/guide/contracts#constraints), so the action strips it before saving.

Both endpoints return a post, so the fields go in a partial:

```crystal [src/views/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

```crystal [src/views/posts/create_post.jbuilder]
json.partial! "posts/partials/post", post: post
```

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
```

Try it:

```sh
curl localhost:3000/posts -H 'Content-Type: application/json' -d '{"title":"Hello","body":"My first post"}'
curl localhost:3000/posts/1
curl localhost:3000/posts/abc     # 422: the id isn't a number
curl localhost:3000/posts/999     # 404
```

## 5. Let only the admin write

Right now anyone can post. A **filter** is a method that runs before an action and can stop it. Add one to the base action:

```crystal [src/actions/base_action.cr]
require "crypto/subtle"

abstract class Blog::BaseAction < ::BaseAction
  # ... store and not_found, as before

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

`byebye` stops the request: the action doesn't run, and the body isn't even read. Ask for the filter where you need it:

```crystal [src/actions/posts.cr]
post "/posts", :create_post, before: authenticate do
```

Restart with a token, and use it:

```sh
BLOG_ADMIN_TOKEN=secret bin/cobo dev
```

```sh
curl localhost:3000/posts -H 'Authorization: Bearer secret' \
  -H 'Content-Type: application/json' -d '{"title":"Hello again","body":"From the admin"}'
```

Without the header you now get a `401`.

## 6. Add comments

A second table, with `bin/cobo db new create_comments`:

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

Its queries:

```sql [db/queries/comments.sql]
-- name: ListCommentsForPost :many
SELECT id, post_id, author, body, created_at FROM comments
WHERE post_id = sqlc.arg(post_id)
ORDER BY id;

-- Inserts only when the post exists, so a missing post is a nil result
-- rather than a foreign key error.
-- name: CreateComment :one
INSERT INTO comments (post_id, author, body)
SELECT posts.id, sqlc.arg(author), sqlc.arg(body) FROM posts WHERE posts.id = sqlc.arg(post_id)
RETURNING comments.id, comments.post_id, comments.author, comments.body, comments.created_at;
```

```sh
bin/cobo db migrate
bin/cobo generate
```

One contract covers the whole request, so `post_id` from the path sits next to the fields from the body:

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

```crystal [src/views/comments/partials/comment.jbuilder]
# locals: comment
json.id comment.id
json.author comment.author
json.body comment.body
json.created_at comment.created_at.to_rfc3339
```

```crystal [src/views/comments/create_comment.jbuilder]
json.partial! "comments/partials/comment", comment: comment
json.post_id comment.post_id
```

Show the comments with their post. Load them in `:show_post`, just above `render`:

```crystal [src/actions/posts.cr]
comments = store.list_comments_for_post(post_id: post.id)
```

and add them to its template:

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

```sh
curl localhost:3000/posts/1/comments -H 'Content-Type: application/json' -d '{"author":"Ada","body":"Nice post"}'
curl localhost:3000/posts/1
```

## 7. List posts, with their comments

A list needs a page and a page size, within limits:

```crystal [src/contracts/posts/list_posts_contract.cr]
class Posts::ListPostsContract < RequestValidation::Contract
  schema do
    optional :page, Int32, gteq: 1
    optional :per_page, Int32, gteq: 1, lteq: 100
  end
end
```

Each post should come with its comments. Loading them inside a loop would run one query per post, the [N+1 problem](/guide/n-plus-one). Instead, one query loads the comments of the whole page:

```sql [db/queries/comments.sql]
-- name: ListCommentsForPosts :many
SELECT id, post_id, author, body, created_at FROM comments
WHERE post_id = ANY(sqlc.arg(post_ids)::bigint[])
ORDER BY id;
```

Run `bin/cobo generate`, then add the endpoint at the top of `Posts`:

```crystal [src/actions/posts.cr]
get "/posts", :list_posts do
  input = validate(ListPostsContract)
  pagination = Runcobo::Pagination.new(input.page, input.per_page)
  posts = store.list_posts(row_limit: pagination.per_page, row_offset: pagination.offset)
  total = store.count_posts.total
  # One query for the comments of every post on the page, not one per post.
  comments = store.list_comments_for_posts(post_ids: posts.map(&.id.as(Int64?))).group_by(&.post_id)
  render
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

```sh
curl 'localhost:3000/posts?per_page=1'
curl 'localhost:3000/posts?per_page=500'    # 422: at most 100
```

`.as(Int64?)` looks odd. The generated method takes an `Array(Int64?)`, and in Crystal an `Array(Int64)` isn't one, so the map builds the right kind.

## 8. Update and delete

`PATCH` should change only the fields the client sent. The query takes a flag for each:

```sql [db/queries/posts.sql]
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

and the contract gives every field a `_present?` method to fill it with. After `bin/cobo generate`:

```crystal [src/contracts/posts/update_post_contract.cr]
class Posts::UpdatePostContract < RequestValidation::Contract
  schema do
    required :id, Int64                                               # from the path
    optional :title, String, filled: true, strip: true, max_size: 200 # from the body
    optional :body, String, filled: true, max_size: 20_000
  end
end
```

```crystal [src/contracts/posts/delete_post_contract.cr]
class Posts::DeletePostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
```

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

delete "/posts/:id", :delete_post, before: authenticate do
  input = validate(DeletePostContract)
  if store.delete_post(id: input.id) > 0
    render_empty status_code: 204
  else
    not_found "post"
  end
end
```

```crystal [src/views/posts/update_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
```

`:execrows` returns the number of deleted rows, so `0` means there was no such post. `ON DELETE CASCADE` in the comments table removes a post's comments with it.

## 9. Add an HTML home page

The home page lists recent posts with their number of comments. A `JOIN` gets both in one query:

```sql [db/queries/posts.sql]
-- name: ListRecentPostsWithCommentCounts :many
SELECT posts.id, posts.title, posts.created_at, count(comments.id) AS comments_count
FROM posts
LEFT JOIN comments ON comments.post_id = posts.id
GROUP BY posts.id
ORDER BY posts.id DESC
LIMIT sqlc.arg(row_limit);
```

Run `bin/cobo generate`, then render it with [Water](/guide/views#water), which writes HTML in Crystal:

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
    }
    body {
      yield_content
    }
  }
end
```

The text lives in a translation file. `count:` picks "1 comment" or "2 comments":

```yaml [config/locales/app.en.yml]
en:
  layouts:
    title: "Blog"
  home:
    heading: "Blog"
    empty: "No posts yet. Create one with POST /posts."
    comments:
      one: "%{count} comment"
      other: "%{count} comments"
```

Open [http://localhost:3000](http://localhost:3000). A post titled `<script>alert(1)</script>` shows up as text, because Water escapes what goes inside tags.

The finished blog also speaks Chinese: a second file of translations, and a filter that reads the browser's language. [Translations](/guide/i18n) shows how.

## 10. Test it

Specs send requests through the app in memory and use a real database, `blog_test`. In `spec/spec_helper.cr`, which `cobo init` wrote, add a token, a clean database for every example and two helpers:

```crystal [spec/spec_helper.cr]
ENV["BLOG_ADMIN_TOKEN"] = "test-token"

# Start every example from empty tables.
Spec.before_each do
  TEST_DB.exec "TRUNCATE posts, comments RESTART IDENTITY CASCADE"
end

def admin_headers
  HTTP::Headers{"Content-Type" => "application/json", "Authorization" => "Bearer test-token"}
end

def json(response : HTTP::Client::Response) : JSON::Any
  JSON.parse(response.body)
end
```

```crystal [spec/posts_spec.cr]
require "./spec_helper"

describe "POST /posts" do
  it "requires the admin token" do
    dispatch("POST", "/posts", %({"title":"Hello","body":"World"}), json_headers).status_code.should eq(401)
    TEST_STORE.count_posts.total.should eq(0)
  end

  it "reports every invalid field" do
    response = dispatch("POST", "/posts", %({"title":""}), admin_headers)

    response.status_code.should eq(422)
    json(response)["errors"].as_a.map(&.["path"][0].as_s).sort.should eq(["body", "title"])
  end
end
```

The store can report every query it runs, so "no N+1" is something you can test:

```crystal [spec/posts_spec.cr]
describe "GET /posts" do
  it "loads the comments of a page with a fixed number of queries" do
    3.times { |i| TEST_STORE.create_comment?(post_id: TEST_STORE.create_post(title: "P#{i}", body: "b").id, author: "A", body: "c") }
    queries = [] of String
    store = TEST_STORE.with_observer(->(event : Blog::Store::QueryEvent) { queries << event.query_name; nil })

    dispatch("GET", "/posts", handler: Blog::RouteHandler.new(store)).status_code.should eq(200)

    queries.should eq(["ListPosts", "CountPosts", "ListCommentsForPosts"])
  end
end
```

```sh
bin/cobo test --prepare   # creates blog_test, applies the migrations, runs the specs
```

## One more thing: sample data

Point `seed_command` in `runcobo.yml` at a script, and `cobo dev` fills a new database for the next person who checks out the project:

```yaml [runcobo.yml]
seed_command: [crystal, run, src/seed.cr]
```

```crystal [src/seed.cr]
require "./app"

Blog::Store.open(ENV["DATABASE_URL"]) do |store|
  if store.count_posts.total.zero?
    welcome = store.create_post(title: "Welcome to the blog", body: "This post was created by src/seed.cr.")
    store.create_comment?(post_id: welcome.id, author: "Ada", body: "First!")
  end
end
```

Your own database already exists, so run it once with `bin/cobo db seed`.

## Where next

- [Deployment](/guide/deployment): put it on a server.
- [OpenAPI Documents](/guide/openapi): add Swagger UI.
- [Security](/guide/security): real sign-ins, rate limits and a checklist.
- [Query Recipes](/guide/query-recipes): filters, joins and transactions.
