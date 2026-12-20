---
description: Generate typed Crystal query methods from SQL with cobo generate, sqlc and crsql, and what each query kind generates.
---

# Code Generation

`cobo generate` runs [crsql](https://github.com/shootingfly/sqlc-gen-crystal), Runcobo's SQL-first data access, to turn SQL queries into typed Crystal methods. crsql uses [sqlc](https://sqlc.dev) to analyze your migrations (the schema) and your named queries (the API).

## Requirements

- Crystal and Shards
- [sqlc](https://docs.sqlc.dev/en/latest/overview/install.html) `1.31.1` on your `PATH`
- A [`runcobo.yml`](/cli/configuration)

You don't add crsql to your `shard.yml`. On first use, `cobo` installs the version pinned by the framework into `.local/runcobo/codegen/` and compiles `bin/crsql`. It's rebuilt automatically when you upgrade Runcobo to a version that pins a different generator.

## Configure sqlc

`cobo init` writes this file:

```yaml [sqlc.yaml]
version: "2"
plugins:
  - name: crystal
    process:
      cmd: crsql
      format: json
sql:
  - engine: postgresql
    schema: db/migrations
    queries: db/queries
    codegen:
      - plugin: crystal
        out: src/persistence/generated
        options:
          module: Blog::Store
```

The schema is read straight from `db/migrations` — there's no separate schema file to keep in sync. `engine` is `postgresql`, `mysql` or `sqlite`; `out` is where the code goes, and `module` names the module it defines. [crsql](https://github.com/shootingfly/sqlc-gen-crystal) documents its other options.

## Write queries

Each query in `db/queries/` starts with a comment that names it and says what it returns:

```sql [db/queries/posts.sql]
-- name: GetPost :one
SELECT id, title, body, created_at, updated_at FROM posts WHERE id = sqlc.arg(id);

-- name: ListPosts :many
SELECT id, title, body, created_at FROM posts
ORDER BY id DESC
LIMIT sqlc.arg(row_limit) OFFSET sqlc.arg(row_offset)::bigint;

-- name: DeletePost :execrows
DELETE FROM posts WHERE id = sqlc.arg(id);
```

Use `sqlc.arg(name)` for parameters and `sqlc.narg(name)` for nullable ones. See [Database Access](/guide/database) for how the generated store is used in actions.

## Generate

```sh
bin/cobo generate
```

Writes the generated code to `src/persistence/generated/`. Commit it and never edit it by hand — change the SQL and regenerate.

## What gets generated

Each query becomes a method on `Blog::Store::Queries`, named after the query in snake case. Its keyword arguments are the query's parameters, typed from the schema: `sqlc.narg` and nullable columns give a nilable type, and a `::bigint[]` parameter gives `Array(Int64?)`. A query that returns rows also gets a struct with a getter per column, such as `GetPostRow`.

The comment's annotation decides what the method returns:

| Annotation | Generated methods | Returns |
| --- | --- | --- |
| `:one` | `get_post(id:)` | The row; raises `DB::NoResultsError` if there's none |
| | `get_post?(id:)` | The row, or `nil` |
| `:many` | `list_posts(row_limit:, row_offset:)` | An `Array` of rows, possibly empty |
| | `list_posts(row_limit:, row_offset:) { \|row\| ... }` | `nil`; yields each row as it's read, without building an array |
| `:execrows` | `delete_post(id:)` | The number of affected rows, an `Int64` |
| `:exec` | One method | Runs the statement, for when you need neither rows nor a count |

Use the `?` method when "no row" is an expected answer, such as a missing record behind a `404`, and the plain one when a missing row is a bug.

`Blog::Store` itself has:

| Member | Description |
| --- | --- |
| `Blog::Store.open(url, observer: nil) { \|store\| ... }` | Opens a connection pool and yields a `Queries` on it. `main.cr` calls it once. |
| `Blog::Store.unique_violation?(error)`, `deadlock?(error)`, `lock_timeout?(error)` | Whether a database exception was a unique-index violation, a deadlock or a lock timeout, by its error code. See [Error Handling](/guide/errors#expected-errors-respond-explicitly). |
| `Queries.new(db, statement_timeout: nil, observer: nil)` | A `Queries` on a `DB::Database`, connection or transaction you opened yourself, as `spec/spec_helper.cr` does with `TEST_STORE`. |
| `store.transaction { \|tx\| ... }` | Runs the block in a transaction and yields a `Queries` bound to it. It commits when the block returns and rolls back if it raises. See [Transactions](/guide/query-recipes#transactions). |
| `store.with_observer(callback)` | A copy that calls `callback` with a `Blog::Store::QueryEvent` — `query_name`, `duration`, `error`, `success?` — after each query. [`Runcobo::QueryLog`](/guide/logging#database-queries) is one; a spec can [count queries](/guide/n-plus-one#prove-it-with-a-spec) with another. |
| `store.with_timeout(span)` | A copy whose queries are cancelled after `span`; on PostgreSQL it sets `statement_timeout` for each one. `nil` removes the timeout. |
| `store.with_transaction(tx)` | A copy that runs its queries in a `DB::Transaction` you already have. |

The `with_*` methods return a new `Queries` and leave the original unchanged, so you can narrow one call: `store.with_timeout(2.seconds).list_posts(row_limit: 20, row_offset: 0)`.

## Check in CI

```sh
bin/cobo generate --check
```

Generates into a temporary directory and compares the result with your committed files, without rewriting anything. It fails with the list of differing files if someone changed SQL without regenerating.

## Other commands

```sh
bin/cobo crsql-build          # build bin/crsql without generating
bin/cobo crsql --help         # pass arguments straight to crsql
```

The generator is a development tool only. Your compiled application needs just the generated code and the database driver (`pg`, `mysql` or `sqlite3`).
