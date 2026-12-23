---
description: Create databases, write and undo SQL migrations, check that rollbacks work, and migrate production.
---

# Migrations

A migration is a SQL file with a way forward and a way back:

```sh
bin/cobo db new create_comments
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

```sh
bin/cobo db migrate
bin/cobo generate      # if queries use the new table
```

Once a migration has run anywhere but your own machine, don't edit it. Write a new one.

`cobo` works with PostgreSQL, MySQL and SQLite. It reads which one from `engine` in `sqlc.yaml`, and runs migrations with [dbmate](https://github.com/amacneil/dbmate), which it downloads for you the first time.

## Commands

| Command | |
| --- | --- |
| `db new NAME` | Write an empty migration, named with the current UTC time |
| `db migrate` | Apply the ones that haven't run |
| `db rollback` | Undo the latest |
| `db status` | List what has run and what hasn't |
| `db prepare` | Create the database if it's missing, then migrate. A new development database is also seeded |
| `db seed` | Run your [`seed_command`](/cli/configuration#development-server) |
| `db console` | Open `psql`, `mysql` or `sqlite3` |
| `db ensure` | Only create the database |
| `db wait` | Wait until the server accepts connections |
| `db verify` | [Check that rollbacks work](#check-that-rollbacks-work) |
| `db snapshot` | [Write the current structure](#schema-snapshot) to a file |

They work on the development database. Add `test`, `staging` or `production` for another: `bin/cobo db status production`. `prepare` and `ensure` are for development and test only, and `verify` and `snapshot` always use the test database.

`bin/cobo db migrate --help` lists a command's options.

## Local databases

For PostgreSQL and MySQL, `cobo` uses a server you run, any way you like. SQLite databases are files in `.local/sqlite/`. The defaults are

```text
postgresql://postgres@127.0.0.1:5432/blog_development
mysql://root@127.0.0.1:3306/blog_development
sqlite3:./.local/sqlite/blog_development.sqlite3
```

and the same with `_test`. Another user or port goes in [`runcobo.yml`](/cli/configuration#local-database), and a full URL in `DEVELOPMENT_DATABASE_URL` and `TEST_DATABASE_URL`. These must name `blog_development` or `blog_test` on your own machine, so a local command never reaches another database.

You need the database's own programs: `psql` and `pg_dump`, `mysql` and `mysqldump`, or `sqlite3`.

## The rules

- File names start with 14 digits, all different, and run in that order.
- A migration older than one that has already run is refused.
- Every file has a `-- migrate:up` line. Put the way back under `-- migrate:down`.
- What has run is recorded in a table, `schema_migrations`.

## Check that rollbacks work

A rollback is code nobody runs until they need it badly. This runs all of them:

```sh
bin/cobo db verify
```

In a temporary place, it applies each migration, undoes it and applies it again, and compares the structure each time. It fails if undoing doesn't bring back exactly what was there. Run it in CI.

It checks structure, not data. On PostgreSQL it uses a temporary schema, so don't write `public.` in front of names, and don't use `CREATE SCHEMA` or `SET search_path`. On MySQL, your user must be allowed to create and drop databases.

## Schema snapshot

```sh
bin/cobo db snapshot
```

Writes `db/schema.snapshot.sql`, the structure all your migrations add up to. It's for people to read. Nothing uses it, so commit it or ignore it as you like.

## Staging and production

```sh
export PRODUCTION_DATABASE_URL="postgresql://app@db.internal:5432/blog"
bin/cobo db status production --exit-code      # 1 if something is pending
bin/cobo db migrate production --wait --migration-lock-timeout 2m
```

Only `STAGING_DATABASE_URL` and `PRODUCTION_DATABASE_URL` count here. Use the migration files of the release you're deploying.

| | PostgreSQL | MySQL | SQLite |
| --- | --- | --- | --- |
| Encryption, unless your URL says otherwise | `sslmode=verify-full` | `tls=true` | |
| Two deploys at once | The second waits for the first | Not protected, so run one at a time | Not protected |

`verify-full` and `tls=true` check the server's certificate. The lock on PostgreSQL needs a direct connection, not one through a pooler in transaction mode.

| Option | For | |
| --- | --- | --- |
| `--wait` | `migrate`, `rollback`, `status` | Wait for the server first |
| `--wait-timeout TIME`, `--wait-interval TIME` | the same and `wait` | How long, and how often to try. `60s` and `1s` |
| `--migration-lock-timeout TIME` | `migrate`, `rollback` | How long to wait for another deploy. `5m`, PostgreSQL only |
| `--migration-application-name` | `migrate`, `rollback` | Show the migration's version in PostgreSQL's list of connections |
| `--verbose` | `migrate`, `rollback` | Print the result of each statement |
| `--exit-code`, `--quiet` | `status` | Exit with `1` if something is pending, and print nothing |
