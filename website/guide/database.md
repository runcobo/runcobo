---
description: Use PostgreSQL in a Runcobo app — migrations, SQL queries compiled into typed Crystal methods, and using them in actions.
---

# Database Access

Runcobo's data access is **[crsql](https://github.com/shootingfly/sqlc-gen-crystal)**, built for Runcobo. It's SQL-first, not an ORM: you write each query as a named SQL statement, and `cobo generate` turns it into a typed Crystal method you call from actions. It works with **PostgreSQL, MySQL and SQLite**.

## How it fits together

<Flow vertical>
  <FlowStep title="Write migrations and queries" code="db/migrations/*.sql  ·  db/queries/*.sql" />
  <FlowStep title="Generate" code="bin/cobo generate" note="Checks each query against your migrations." />
  <FlowStep title="Get typed methods" code="src/persistence/generated/queries.cr" note="Blog::Store — one method per query." />
  <FlowStep title="Call them from actions" code="store.get_post?(id: input.id)" note="main.cr opens the store and hands it to actions." />
</Flow>

The rest of this page builds the schema of the [blog example](/guide/example) — posts and their comments — on PostgreSQL. You need a PostgreSQL server running locally and [sqlc](https://docs.sqlc.dev/en/latest/overview/install.html) `1.31.1` on your `PATH`. Using MySQL or SQLite? The steps are the same — see [what changes](#mysql-and-sqlite).

## 1. What `cobo init` set up

`bin/cobo init` (PostgreSQL is the default) already wrote everything the database needs. There's nothing to add; here's what each file does:

| File | What it does |
| --- | --- |
| `shard.yml` | Lists the `pg` driver next to `runcobo`. |
| `runcobo.yml` | Names the local databases: `database_prefix: blog` gives `blog_development` and `blog_test`. |
| `sqlc.yaml` | Tells sqlc where the SQL lives and where to write the Crystal code. |
| `db/migrations/` | Your migrations. Empty for now. |
| `db/queries/health.sql` | A `Ping` query, so there's generated code from the start. `spec/store_spec.cr` uses it to check the test database. |
| `src/web/handlers.cr`, `src/actions/base_action.cr` | Put the store on each request and give actions a `store` method — see [step 4](#_4-give-actions-a-store). |
| `src/app.cr` | Requires `pg` and the generated queries. |
| `src/main.cr` | Opens the store and starts the server. |

`cobo` connects to the PostgreSQL server at `127.0.0.1:5432` as `postgres`; set `database_user` and `database_port` in `runcobo.yml` if yours differs.

`sqlc.yaml` is the one you'll read most:

```yaml [sqlc.yaml]
version: "2"
plugins:
  - name: crystal
    process:
      cmd: crsql
      format: json
sql:
  - engine: postgresql
    schema: db/migrations          # tables come from your migrations
    queries: db/queries            # your named queries
    codegen:
      - plugin: crystal
        out: src/persistence/generated
        options:
          module: Blog::Store      # the generated module
```

See [runcobo.yml](/cli/configuration) and [Code Generation](/cli/codegen) for every option.

## 2. Create the tables

Write one migration per table. `bin/cobo db new create_posts` writes an empty one, named with the current UTC time; fill in both sections:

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

Create the development database and apply them:

```sh
bin/cobo db prepare
```

`cobo` creates `blog_development` on your PostgreSQL server and runs the migrations. See [Migrations](/cli/database) for the details.

## 3. Write queries and generate code

Each query starts with a comment naming it and saying what it returns — `:one` row or `:many` rows here; [Code Generation](/cli/codegen#what-gets-generated) lists every kind:

```sql [db/queries/posts.sql]
-- name: GetPost :one
SELECT id, title, body, created_at, updated_at FROM posts WHERE id = sqlc.arg(id);

-- name: CreatePost :one
INSERT INTO posts (title, body) VALUES (sqlc.arg(title), sqlc.arg(body))
RETURNING id, title, body, created_at, updated_at;
```

```sql [db/queries/comments.sql]
-- name: ListCommentsForPost :many
SELECT id, post_id, author, body, created_at FROM comments
WHERE post_id = sqlc.arg(post_id)
ORDER BY id;
```

`sqlc.arg(name)` declares a parameter. Generate:

```sh
bin/cobo generate
```

This writes `src/persistence/generated/queries.cr`. For each query you get a method on `Blog::Store::Queries` and a struct for its rows:

```crystal
# Generated — do not edit. Shown simplified.
module Blog::Store
  struct GetPostRow
    getter id : Int64
    getter title : String
    getter body : String
    getter created_at : Time
    getter updated_at : Time
  end

  class Queries
    def get_post(*, id : Int64) : GetPostRow           # raises if no row
    def get_post?(*, id : Int64) : GetPostRow?         # nil if no row
    def create_post(*, title : String, body : String) : CreatePostRow
    def list_comments_for_post(*, post_id : Int64) : Array(ListCommentsForPostRow)
  end
end
```

The types come from your schema: `title` is `String` because the column is `NOT NULL`. Commit the generated file, and run `bin/cobo generate` again whenever you change a migration or a query.

## 4. Give actions a store

The generated `Blog::Store.open(url)` opens a connection pool and yields a `Blog::Store::Queries` — the object you call queries on. `cobo init` wrote `src/main.cr` to open it once, when the app starts:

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

- `Blog::RouteHandler`, in `src/web/handlers.cr`, puts the store on each request's context, and `Blog::BaseAction#store` reads it back. [Dependency injection](/guide/server#dependency-injection) shows both and explains why nothing is global.
- The `observer` adds each request's query count and database time to its [access log](/guide/logging#database-queries).
- Specs build a `Blog::RouteHandler` with a store on the test database and [dispatch requests](/guide/testing#setup) through it.

Start the app with `bin/cobo dev`. It prepares the database and runs `src/main.cr` with `DATABASE_URL` pointing at `blog_development`.

## 5. Use it in actions

Each endpoint is three files in `src/actions/posts/` — the action, its contract and its template ([why](/guide/project-structure#one-endpoint-three-files)). Showing a post with its comments:

```crystal [src/actions/posts/show_post_contract.cr]
class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
```

```crystal [src/actions/posts/show_post.cr]
class Posts::ShowPost < Blog::BaseAction
  get "/posts/:id"

  call do
    input = validate(ShowPostContract)
    if post = store.get_post?(id: input.id)
      comments = store.list_comments_for_post(post_id: post.id)
      render
    else
      render_json({error: "post_not_found"}, status_code: 404)
    end
  end
end
```

```crystal [src/actions/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

```crystal [src/actions/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

The contract hands you an `Int64`; the query method expects exactly that. The template lists the fields to return one by one — a row is a data-access result, not an API response, so adding a column never leaks it to clients.

Creating a post calls `store.create_post(title: input.title, body: input.body)` the same way; the [blog example](/guide/example#_8-creating-updating-and-deleting) has it, with the filter that protects it.

That's the whole workflow. For filters, joins, partial updates and transactions, see [Query Recipes](/guide/query-recipes). Coming from Rails? The [Rails → Runcobo Map](/migrate/rails-map#data-active-record) shows where Active Record's pieces went.

## MySQL and SQLite

crsql generates the same kind of typed methods for MySQL and SQLite, and actions use them exactly as above. `bin/cobo init --database mysql` (or `sqlite`) writes the right files from the start. Two things differ:

**The driver** in `shard.yml`, and `DATABASE_URL`:

::: code-group

```yaml [PostgreSQL]
pg:
  github: will/crystal-pg
  version: ~> 0.31.0
# DATABASE_URL=postgresql://postgres@127.0.0.1:5432/blog_development
```

```yaml [MySQL]
mysql:
  github: crystal-lang/crystal-mysql
  version: ~> 0.18.0
# DATABASE_URL=mysql://root@127.0.0.1:3306/blog_development
```

```yaml [SQLite]
sqlite3:
  github: crystal-lang/crystal-sqlite3
  version: ~> 0.24.0
# DATABASE_URL=sqlite3:./.local/sqlite/blog_development.sqlite3
```

:::

Require the matching driver in `src/app.cr` (`require "mysql"` or `require "sqlite3"` instead of `require "pg"`).

**The engine** in `sqlc.yaml`: `engine: mysql` or `engine: sqlite`.

**Nothing else.** `cobo db`, `cobo dev`, `cobo test` and `cobo generate` read the engine from `sqlc.yaml`. For MySQL, `cobo` uses a server you already run; for SQLite, database files live in `.local/sqlite/`. See [Migrations](/cli/database) for the defaults and what each engine needs.

Write queries in your engine's SQL dialect: the examples in this guide use PostgreSQL features such as `RETURNING`, which MySQL doesn't have. crsql's [MySQL](https://github.com/shootingfly/sqlc-gen-crystal/blob/main/docs/mysql.md) and [SQLite](https://github.com/shootingfly/sqlc-gen-crystal/blob/main/docs/sqlite.md) guides cover types, connections and engine-specific details.
