---
description: Every setting in runcobo.yml, and the environment variables cobo reads.
---

# runcobo.yml

`runcobo.yml` has the settings for `cobo`. Your running app never reads it, so production secrets don't belong here.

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

Only `name` and `database_prefix` are required. An unknown setting is an error, so a typo doesn't go unnoticed. Commands are lists: each element is one argument, without a shell.

## Local database

| Setting | Default | |
| --- | --- | --- |
| `database_prefix` | required | `blog` names the databases `blog_development` and `blog_test`. Lowercase letters, digits and `_` |
| `database_user` | `postgres` or `root` | For PostgreSQL or MySQL |
| `database_port` | `5432` or `3306` | |

If you need a password, put a full URL in [`DEVELOPMENT_DATABASE_URL`](#environment-variables) and `TEST_DATABASE_URL`.

## Development server

| Setting | |
| --- | --- |
| `development_environment` | Variables for `dev`, `console`, `runner` and `task` in development. One already set in your shell wins |
| `secret_environment` | A variable to fill with a random secret. It's made once and kept in `.local/`, so sessions survive a restart |
| `public_base_environment` | A variable to fill with the app's address, `http://$HOST:$PORT` |
| `seed_command` | Fills a new development database. Run by `cobo db seed`, and by `cobo dev` and `cobo db prepare` when they create the database |
| `application_entry` | The file `console` and `runner` load. `src/app.cr` by default |
| `tasks` | [Your own commands](/cli/#cobo-task), each with a `command` and an optional `description` |

## Paths

Change these only if your project is laid out differently, and keep `sqlc.yaml` in step.

| Setting | Default |
| --- | --- |
| `migration_directory` | `db/migrations` |
| `snapshot_path` | `db/schema.snapshot.sql` |
| `generator_config` | `sqlc.yaml` |
| `generator_inputs` | `[db/migrations, db/queries]` |
| `generator_binary` | `bin/crsql` |
| `generated_directory` | `src/persistence/generated` |

## Environment variables

| Variable | Used for |
| --- | --- |
| `DEVELOPMENT_DATABASE_URL` | The development database, instead of the default. It must still be named `<prefix>_development` and be on your machine |
| `TEST_DATABASE_URL` | The same, for `<prefix>_test` |
| `STAGING_DATABASE_URL` | Every command you give `staging` |
| `PRODUCTION_DATABASE_URL` | Every command you give `production` |

`cobo` ignores `DATABASE_URL` on purpose, and variables such as `PGHOST` too. A leftover in your shell can't point a command at the wrong database.
