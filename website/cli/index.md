---
description: Every cobo command — run the app, its database, tests, a console, scripts and deploys.
---

# cobo CLI

`cobo` runs everything around your app while you develop and deploy it. `shards install` builds it into `bin/cobo`. The app itself doesn't need it.

```sh
bin/cobo --help
```

| Every day | |
| --- | --- |
| [`dev`](#cobo-dev) | Run the app, and rebuild it when you save |
| [`test`](#cobo-test) | Run the specs on the test database |
| [`generate`](/cli/codegen) | Turn SQL into typed methods |
| [`db ...`](/cli/database) | Create, migrate, seed and open databases |
| [`routes`](#cobo-routes) | List every route |
| [`openapi`](#cobo-openapi) | Write the API document |

| Now and then | |
| --- | --- |
| [`init`](#cobo-init) | Set up a new project |
| [`add deploy`, `add openapi`, `add queue`](#cobo-add) | Add a feature to a project |
| [`console`](#cobo-console) | Try things out with the app loaded |
| [`runner FILE`](#cobo-runner) | Run a script with the app loaded |
| [`task list`, `task run NAME`](#cobo-task) | Run your own commands |
| [`crsql`, `crsql-build`](/cli/codegen#other-commands) | Use the query generator directly |
| `version` | Print the version |

`cobo --root PATH ...` works on a project in another folder. Settings are in [`runcobo.yml`](/cli/configuration).

## `cobo dev`

```sh
bin/cobo dev
```

Creates the development database if it's missing, applies migrations, builds `src/main.cr` and runs it. When you save a file, it builds again and swaps the server.

- **If your change doesn't compile,** you see the error and the old server keeps running.
- **If nothing changed since last time,** it starts the previous build at once.
- **When it creates the database,** it also runs your [`seed_command`](/cli/configuration#development-server).

It watches Crystal files and templates in `src/`, translations in `config/locales/`, and `shard.lock`. Files in `public/` are read as they are, so they need no restart.

It doesn't notice three things:

| After you change | Run |
| --- | --- |
| A query in `db/queries/` | `bin/cobo generate` |
| A migration | `bin/cobo db migrate` |
| `runcobo.yml` or `sqlc.yaml` | `bin/cobo dev` again |

The app gets `RUNCOBO_ENV=development`, `DATABASE_URL`, and the variables from [`runcobo.yml`](/cli/configuration#development-server). Without a `sqlc.yaml`, there's no database, and `cobo dev` skips that part.

To force a full build, delete `.local/runcobo/dev/`.

## `cobo test`

```sh
bin/cobo test                          # crystal spec, on the test database
bin/cobo test --prepare                # create and migrate it first
bin/cobo test spec/posts_spec.cr -- --verbose
```

With [OpenAPI](/guide/openapi#keep-it-true) on, it also compares every request with your API document. See [Testing](/guide/testing).

## `cobo routes`

```sh
bin/cobo routes
bin/cobo routes --no-color > routes.txt
```

Prints each route with its action. It needs no database.

### Another entry file {#how-routes-and-openapi-find-the-app}

`routes` and `openapi` load `src/app.cr`. If yours is elsewhere, pass `--require src/route_loader.cr`. The file must define the actions [without starting the server](/guide/project-structure#app-cr-loads-main-cr-starts). Without either, they load `src/runcobo.cr` and everything in `src/actions/` and `src/contracts/`.

## `cobo openapi`

```sh
bin/cobo openapi                              # write the document
bin/cobo openapi --check                      # for CI: fail if it's wrong or out of date
bin/cobo openapi --explain posts.createPost   # where each part comes from
bin/cobo openapi --extract ja                 # list texts to translate
bin/cobo openapi --vendor-ui                  # keep a copy of Swagger UI in the project
```

See [OpenAPI Documents](/guide/openapi).

## `cobo console`

```sh
bin/cobo console              # development
bin/cobo console production
```

Opens Crystal's interpreter with your app loaded. It needs a Crystal that includes the interpreter.

`staging` and `production` connect through `STAGING_DATABASE_URL` and `PRODUCTION_DATABASE_URL`, from the machine you're on. The same goes for `runner` and `task`.

It loads [`application_entry`](/cli/configuration#development-server), `src/app.cr` by default.

## `cobo runner`

```sh
bin/cobo runner scripts/backfill.cr -- --dry-run
bin/cobo runner scripts/backfill.cr production
```

Compiles and runs a script after loading your app. Arguments after `--` go to the script.

## `cobo task`

Give your own commands a name in `runcobo.yml`:

```yaml [runcobo.yml]
tasks:
  rebuild-search:
    description: Rebuild the search index
    command: [crystal, run, src/jobs/rebuild_search.cr, --]
```

```sh
bin/cobo task list
bin/cobo task run rebuild-search -- books
bin/cobo task run rebuild-search production -- books
```

They run from the project's folder. In development, `DATABASE_URL` is always the local database, whatever your shell says. Each argument is passed on as it is, without a shell.

## `cobo init`

```sh
bin/cobo init                       # PostgreSQL
bin/cobo init --database mysql      # or sqlite, or none
```

Run it once, in a project from `crystal init app` with Runcobo installed ([Installation](/guide/installation)). It

- writes the [standard layout](/guide/project-structure), with settings, a base action, a spec helper and English formats,
- adds the database driver, and generates the first query code (which needs sqlc),
- writes an [`AGENTS.md`](https://agents.md) that tells coding agents how a Runcobo project works. If you have one, it's kept.

It replaces the files of `crystal init` only while they're untouched. If any other file is in the way, it stops before writing anything.

With `--database none`, it leaves out `sqlc.yaml`, `db/`, `src/web/handlers.cr`, the generated queries and `spec/store_spec.cr`.

## `cobo add`

Each adds a feature to an existing project, and keeps files that are already there.

| Command | Writes | Guide |
| --- | --- | --- |
| `bin/cobo add deploy [--docker]` | Scripts in `deploy/` for your own server | [Deployment](/guide/deployment) |
| `bin/cobo add openapi` | `config/openapi/openapi.yml`, `swagger/` and a section in `AGENTS.md` | [OpenAPI](/guide/openapi) |
| `bin/cobo add queue` | Migrations, a worker, a base job and a dashboard. Add the Slate shard first | [Background Jobs](/guide/jobs) |

To switch between systemd and docker, change `MODE` in `deploy/config.sh` and run `add deploy` again for the files the other one uses.
