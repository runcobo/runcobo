---
description: Write SQL, call typed Crystal methods — tables, queries and transactions on PostgreSQL, MySQL or SQLite.
---

# Database Access

You write a query in SQL and give it a name. `cobo generate` turns it into a Crystal method with typed arguments and results:

```sql [db/queries/posts.sql]
-- name: GetPost :one
SELECT id, title, body, created_at FROM posts WHERE id = sqlc.arg(id);
```

```crystal
post = store.get_post?(id: 1)   # a row, or nil
post.title                      # won't compile until you handle nil
```

There are no models and no query builder. The tool behind it is [crsql](https://github.com/shootingfly/sqlc-gen-crystal), built for Runcobo on top of [sqlc](https://sqlc.dev). It works with PostgreSQL, MySQL and SQLite. This page uses PostgreSQL; [the others](#mysql-and-sqlite) differ in two places.

## From a table to an action

You need a project made with `bin/cobo init` and [a database](/guide/installation#what-you-need).

### 1. Create a table

```sh
bin/cobo db new create_posts
```

writes an empty migration. Fill in both halves:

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
bin/cobo db prepare     # create the database if it's missing, then migrate
```

[Migrations](/cli/database) has the rest.

### 2. Write queries

Name each one and say what it returns:

```sql [db/queries/posts.sql]
-- name: GetPost :one
SELECT id, title, body, created_at, updated_at FROM posts WHERE id = sqlc.arg(id);

-- name: ListPosts :many
SELECT id, title, body, created_at FROM posts ORDER BY id DESC LIMIT sqlc.arg(row_limit);

-- name: CreatePost :one
INSERT INTO posts (title, body) VALUES (sqlc.arg(title), sqlc.arg(body))
RETURNING id, title, body, created_at, updated_at;

-- name: DeletePost :execrows
DELETE FROM posts WHERE id = sqlc.arg(id);
```

`sqlc.arg(name)` is a parameter. `sqlc.narg(name)` is one that may be `NULL`.

### 3. Generate

```sh
bin/cobo generate
```

| You wrote | You can call | It returns |
| --- | --- | --- |
| `:one` | `store.get_post?(id: 1)` | The row, or `nil` |
| | `store.get_post(id: 1)` | The row, or raises if there's none |
| `:many` | `store.list_posts(row_limit: 20)` | An array of rows |
| `:execrows` | `store.delete_post(id: 1)` | How many rows changed |
| `:exec` | | Nothing you need |

The types come from your migrations: `title` is a `String` because the column is `NOT NULL`, and `created_at` is a `Time`. If a query names a column that doesn't exist, this step fails, not a request.

Run it again whenever you change a migration or a query, and commit the result.

### 4. Use it

`store` is there in every action:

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
end
```

Use the `?` method when "no row" is a normal answer, and the plain one when a missing row would be a bug.

In the template, list the fields to send. A row isn't an API response, so a column you add later never leaks to clients by itself.

## Transactions

Everything in the block is saved together, or not at all:

```crystal
store.transaction do |tx|
  post = tx.create_post(title: "Hello", body: "World")
  tx.create_comment(post_id: post.id, author: "Ada", body: "First!")
end
```

Call the queries on `tx`, not on `store`. An exception undoes them all. [More about transactions](/guide/query-recipes#save-several-things-together).

## Where `store` comes from

`src/main.cr` opens the database once, when the app starts, and gives the store to the route handler, which puts it on every request. `cobo init` wrote all of it:

| File | Part |
| --- | --- |
| `sqlc.yaml` | Says where the SQL is, which engine it's for and where the code goes |
| `runcobo.yml` | Names your databases: `blog_development` and `blog_test` |
| `src/main.cr` | Opens the store. Its `observer:` puts [query counts in the log](/guide/logging#database-queries) |
| `src/web/handlers.cr` | Puts the store on each request |
| `src/actions/base_action.cr` | Defines `store` |

`cobo` connects to `127.0.0.1` as `postgres`. [Change that](/cli/configuration#local-database) if your server differs.

## MySQL and SQLite

`bin/cobo init --database mysql` or `--database sqlite` sets everything up, and actions look the same. To switch an existing project, change two things.

**The driver,** in `shard.yml` and `src/app.cr`:

::: code-group

```yaml [PostgreSQL]
pg:                                  # require "pg"
  github: will/crystal-pg
  version: ~> 0.31.0
```

```yaml [MySQL]
mysql:                               # require "mysql"
  github: crystal-lang/crystal-mysql
  version: ~> 0.18.0
```

```yaml [SQLite]
sqlite3:                             # require "sqlite3"
  github: crystal-lang/crystal-sqlite3
  version: ~> 0.24.0
```

:::

**The engine,** in `sqlc.yaml`: `engine: mysql` or `engine: sqlite`.

Write queries in your engine's SQL. MySQL, for example, has no `RETURNING`. The crsql guides for [MySQL](https://github.com/shootingfly/sqlc-gen-crystal/blob/main/docs/mysql.md) and [SQLite](https://github.com/shootingfly/sqlc-gen-crystal/blob/main/docs/sqlite.md) cover types and connections.

## Next

- [Query Recipes](/guide/query-recipes): optional filters, joins, partial updates.
- [Pagination](/guide/pagination) and [Avoiding N+1 Queries](/guide/n-plus-one), for lists.
- [Code Generation](/cli/codegen): settings, timeouts and everything the store can do.
