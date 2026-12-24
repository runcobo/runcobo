---
description: How cobo generate turns SQL into typed Crystal methods, what each kind of query gives you, and how to check it in CI.
---

# Code Generation

```sh
bin/cobo generate
```

reads your migrations and the queries in `db/queries/`, and writes a method for each query to `src/persistence/generated/`. Commit the result, and don't edit it. [Database Access](/guide/database) shows it in use; this page is the reference.

It needs [sqlc](https://docs.sqlc.dev/en/latest/overview/install.html) 1.31.1. The generator itself, [crsql](https://github.com/shootingfly/sqlc-gen-crystal), is installed for you the first time, in the version your Runcobo expects. You don't add it to `shard.yml`.

## Kinds of queries

```sql [db/queries/posts.sql]
-- name: GetPost :one
SELECT id, title, body FROM posts WHERE id = sqlc.arg(id);
```

`GetPost` becomes `get_post`, and `:one` decides what it returns:

| | Method | Returns |
| --- | --- | --- |
| `:one` | `get_post(id:)` | The row. Raises `DB::NoResultsError` if there's none |
| | `get_post?(id:)` | The row, or `nil` |
| `:many` | `list_posts(...)` | An array, possibly empty |
| | `list_posts(...) { \|row\| ... }` | One row at a time, without building an array |
| `:execrows` | `delete_post(id:)` | The number of rows it changed, an `Int64` |
| `:exec` | `touch_post(id:)` | Nothing to use |

A row is a struct with a getter for each column, such as `GetPostRow`. Arguments are typed from your tables. `sqlc.narg(name)` and columns that can be `NULL` give a nilable type. A `::bigint[]` gives an `Array(Int64?)`.

## The store

| | |
| --- | --- |
| `Blog::Store.open(url, observer: nil) { \|store\| ... }` | Open a pool of connections. `main.cr` does it once |
| `Blog::Store::Queries.new(db, statement_timeout: nil, observer: nil)` | Queries on a connection you opened yourself, as specs do |
| `store.transaction { \|tx\| ... }` | [All or nothing](/guide/query-recipes#save-several-things-together) |
| `store.with_transaction(tx)` | Join a `DB::Transaction` you already have |
| `store.with_timeout(2.seconds)` | Cancel queries that take longer. On PostgreSQL, this sets `statement_timeout` |
| `store.with_observer(callback)` | Be told about each query: `query_name`, `duration`, `error`, `success?` |
| `Blog::Store.unique_violation?(error)`, `deadlock?(error)`, `lock_timeout?(error)` | [What a database error was](/guide/errors#errors-only-the-database-can-find) |

The `with_...` methods return a new store and leave the old one alone, so one call can have its own limit:

```crystal
store.with_timeout(2.seconds).list_posts(row_limit: 20, row_offset: 0)
```

## Check it in CI

```sh
bin/cobo generate --check
```

fails, and names the files, if someone changed the SQL and forgot to generate.

## Settings

`cobo init` writes `sqlc.yaml`:

```yaml [sqlc.yaml]
version: "2"
plugins:
  - name: crystal
    process:
      cmd: crsql
      format: json
sql:
  - engine: postgresql             # or mysql, sqlite
    schema: db/migrations          # tables come from your migrations
    queries: db/queries
    codegen:
      - plugin: crystal
        out: src/persistence/generated
        options:
          module: Blog::Store      # the generated module
```

crsql's [configuration reference](https://shootingfly.github.io/sqlc-gen-crystal/reference/configuration) has its other options.

## Other commands

```sh
bin/cobo crsql --help      # use crsql directly
bin/cobo crsql-build       # build it without generating
```
