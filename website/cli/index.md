---
description: The cobo command-line tool — routes, development server, console, tasks, database and code generation.
---

# cobo CLI

`cobo` is Runcobo's command-line toolchain for development and deployment. It's a separate binary: your compiled application never loads it.

```text
cobo [--root PATH] COMMAND [arguments...]
```

`--root PATH` runs a command against another project directory.

## Installing

`shards install` builds it into your project's `bin/cobo` when Runcobo is installed or upgraded:

```sh
shards install
bin/cobo --help
```

Or install it globally from a framework checkout with `make install INSTALL_DIR=...`, which also installs a pinned `runcobo-dbmate`. See [Installation](/guide/installation#the-cobo-cli).

## Commands at a glance

| Command | What it does | Needs `runcobo.yml` |
| --- | --- | :---: |
| [`init`](#cobo-init) | Set up a project created by `crystal init app` | |
| [`add deploy`](#cobo-add-deploy) | Write shell scripts that deploy to your own server | |
| [`add openapi`](#cobo-add-openapi) | Turn on OpenAPI documents | |
| [`add queue`](#cobo-add-queue) | Add the background job tables, worker and dashboard | ✓ |
| [`routes`](#cobo-routes) | Print the application's route table | |
| [`openapi`](#cobo-openapi) | Write the OpenAPI document | |
| `version` | Print the framework version | |
| [`dev`](#cobo-dev) | Prepare the database, then run the server and restart it on changes | ✓ |
| [`console`](#cobo-console) | Interactive Crystal console with the app loaded | ✓ |
| [`runner FILE`](#cobo-runner) | Run a Crystal script with the app loaded | ✓ |
| [`task list` / `task run NAME`](#cobo-task) | Run project tasks defined in `runcobo.yml` | ✓ |
| [`test`](#cobo-test) | Run specs against the local test database | ✓ |
| [`db ...`](/cli/database) | Local databases, migrations, seeds, consoles, verification | ✓ |
| [`generate`](/cli/codegen) | Generate typed SQL query code | ✓ |
| [`crsql`, `crsql-build`](/cli/codegen#other-commands) | Run or build the bundled query generator | ✓ |

Commands marked ✓ read the development configuration in [`runcobo.yml`](/cli/configuration).

## `cobo init`

```sh
bin/cobo init [--database postgresql|mysql|sqlite|none]
```

Run once, in a project created by `crystal init app` with Runcobo installed — see [Installation](/guide/installation#create-a-project). It writes the [standard layout](/guide/project-structure), points the target in `shard.yml` at `src/main.cr` and adds the database driver there, runs `shards install` and, with a database, generates the query code (this needs sqlc; if it's missing, install it and run `bin/cobo generate`).

`--database` defaults to `postgresql`; `none` leaves out `sqlc.yaml`, `db/` and the store.

It writes:

| File | With `--database none` |
| --- | --- |
| `runcobo.yml` | ✓ |
| `src/app.cr`, `src/main.cr` | ✓ |
| `src/actions/base_action.cr`, `src/contracts/`, `src/views/` | ✓ |
| `spec/spec_helper.cr` | ✓ |
| `config/locales/app.en.yml`, `config/locales/rosetta.en.yml` | ✓ |
| `public/.gitkeep` | ✓ |
| `AGENTS.md` | ✓ |
| `sqlc.yaml` | — |
| `src/web/handlers.cr` | — |
| `db/migrations/.gitkeep`, `db/queries/health.sql` | — |
| `src/persistence/generated/queries.cr` (generated) | — |
| `spec/store_spec.cr` | — |

It also appends `/.local/` to `.gitignore`.

It creates no endpoints. Until you add a `get "/"` action, `bin/cobo dev` shows a welcome page at [http://localhost:3000](http://localhost:3000); it appears only in development. Placeholder files from `crystal init` are replaced only while unchanged, and any other existing file stops the command before it writes anything.

It also writes an [`AGENTS.md`](https://agents.md) that tells coding agents how a Runcobo project works; edit it as the project grows. An existing `AGENTS.md` is kept.

## `cobo add deploy`

```sh
bin/cobo add deploy [--docker]
```

Writes the scripts in `deploy/` that put the application on a server: two web processes behind nginx, any background workers, migrations on each deploy and rollback to earlier releases. By default the server runs the binaries under systemd; `--docker` runs them in containers instead. See [Deployment](/guide/deployment#deploy-with-cobo-add-deploy).

The scripts are plain shell and belong to your project once written; edit them as you need. Running the command again only adds missing files, so after switching `MODE` in `deploy/config.sh` you can run it with or without `--docker` to add the files the other mode uses.

## `cobo add openapi`

```sh
bin/cobo add openapi
```

Writes `config/openapi/openapi.yml` and the `swagger/` directory, and appends an OpenAPI section to `AGENTS.md` when the project has one. OpenAPI is on while that file exists. Existing files are kept. See [OpenAPI Documents](/guide/openapi).

## `cobo add queue`

```sh
bin/cobo add queue
```

Copies the migrations of the installed [Slate](https://github.com/runcobo/slate) shard for the engine in `sqlc.yaml` into `db/migrations`, stamped with the current UTC time, writes `src/worker.cr`, `src/jobs/job.cr` and `src/jobs/dashboard.cr`, and adds the jobs dashboard to the handlers in `src/main.cr` (or prints the line to add, when `src/main.cr` no longer looks the way `cobo init` wrote it). Add the shard to `shard.yml` and run `shards install` first. Run it again after updating the shard to add its newer migrations; existing files are kept. See [Background Jobs](/guide/jobs).

## `cobo openapi`

```sh
bin/cobo openapi
bin/cobo openapi --check                         # fail when checks fail or the committed document is outdated
bin/cobo openapi --explain posts.createPost      # where each part of an operation comes from
bin/cobo openapi --extract ja                    # add untranslated texts to config/openapi/locales/ja.yml
bin/cobo openapi --vendor-ui                     # save the Swagger UI assets for /docs to swagger/ui/
bin/cobo openapi --require src/route_loader.cr   # use another entry file
```

Compiles your [route-registration file](#how-routes-and-openapi-find-the-app), like `cobo routes`, and writes the document configured in `config/openapi/openapi.yml` (by default `swagger/openapi.json`). It doesn't run tests or connect to a database. It first checks the declarations against the code and writes nothing when a check fails.

## `cobo routes`

Compiles your route-registration file and prints every route:

```sh
bin/cobo routes
bin/cobo routes --require src/route_loader.cr   # use another entry file
bin/cobo routes --no-color > routes.txt
```

It doesn't need `runcobo.yml` or a database.

### How `routes` and `openapi` find the app

`cobo routes` and `cobo openapi` compile a small program that requires one file and then reads the registered routes:

1. the file given with `--require FILE`;
2. otherwise `src/app.cr`;
3. otherwise `src/runcobo.cr`, plus every file under `src/actions/` and `src/contracts/`, when those directories exist.

The file must register actions **without** starting the server — see [Project Structure](/guide/project-structure#app-cr-and-main-cr). These two commands don't read `application_entry` from `runcobo.yml`; that setting is for [`console`](#cobo-console) and [`runner`](#cobo-runner).

Colors are on for terminals and off when output is redirected, when `NO_COLOR` is set, or for `TERM=dumb`. Force either way with `--color` / `--no-color`.

## `cobo dev`

```sh
bin/cobo dev
```

Runs the application and restarts it whenever you change it:

1. Ensures the local development database exists and applies pending migrations (`db prepare development`).
2. Runs `seed_command`, if configured, when step 1 created the database — as Rails' `db:prepare` does, and as `bin/cobo db prepare` does too. Later starts skip it; run [`bin/cobo db seed`](/cli/database) to load the seeds again. If migrating or seeding the new database fails, `cobo dev` says so; fix it and run `bin/cobo db seed`.
3. Builds `src/main.cr` and starts it with the development environment:
   - `RUNCOBO_ENV=development`, so `Runcobo.development?` is true (see [Server](/guide/server#environment)),
   - `DATABASE_URL` pointing at the local development database,
   - each `development_environment` variable that isn't already set,
   - optionally a generated secret and a public base URL (see [configuration](/cli/configuration)).

   If nothing the last build read has changed — the project's files, each shard's files, the Crystal compiler and the environment — it starts that build instead of compiling again. It follows symbolic links, and skips hidden directories such as `.git` and `.local`, `node_modules`, the project's `log/` and `tmp/`, and each shard's `spec/`, `docs/` and `examples/`. To force a build, delete `.local/runcobo/dev/`.
4. Watches for changes and rebuilds.

<Flow>
  <FlowStep title="Save a file" code="src/**/*.cr" note="Also .jbuilder, .water, .ecr, config/locales and shard.lock." />
  <FlowStep title="Build" code="crystal build src/main.cr" note="The old server keeps running meanwhile." />
  <FlowStep title="Swap" note="Stop the old server gracefully, start the new one." />
</Flow>

- **A change that doesn't compile** prints the error and leaves the previous server running. Fix it and save again.
- **What's watched:** `.cr`, `.jbuilder`, `.water` and `.ecr` files under `src/`, translation files under `config/locales/`, and `shard.lock`. Files in `public/` are read from disk, so changes there need no restart. After changing `db/queries/`, run [`cobo generate`](/cli/codegen); the generated code is in `src/`, so the server restarts.
- **Not applied automatically:** new migrations (run `bin/cobo db migrate`) and changes to `runcobo.yml` or `sqlc.yaml` (`cobo dev` tells you to restart it).
- **If the server exits on its own,** `cobo dev` waits for the next change.
- **Ctrl-C** stops the server gracefully, then `cobo dev`.

A project without a `sqlc.yaml` has no database: `cobo dev` skips step 1 and sets no `DATABASE_URL`.

## `cobo console`

```sh
bin/cobo console              # development
bin/cobo console production   # with DATABASE_URL from PRODUCTION_DATABASE_URL
```

Opens the Crystal interpreter (`crystal i`) with your application entry loaded and the development environment set. `staging` and `production` connect through `STAGING_DATABASE_URL` and `PRODUCTION_DATABASE_URL` instead, from the machine you run it on, so that machine needs Crystal and access to the database. Requires a Crystal build that includes the interpreter. The entry is [`application_entry`](/cli/configuration#development-server) from `runcobo.yml`, or `src/app.cr` if present; with neither, the console starts without the app.

## `cobo runner`

```sh
bin/cobo runner scripts/backfill.cr -- --dry-run
bin/cobo runner scripts/backfill.cr production
```

Compiles and runs a Crystal script after loading your application entry (found as for [`console`](#cobo-console)), with the development environment, or against `staging` or `production` as for `console`. Arguments after `--` are passed to the script. The database is not prepared or seeded.

## `cobo task`

Register reusable commands in `runcobo.yml`:

```yaml [runcobo.yml]
tasks:
  rebuild-search:
    description: Rebuild the local search index
    command: [crystal, run, src/jobs/rebuild_search.cr, --]
```

```sh
bin/cobo task list
bin/cobo task run rebuild-search -- books
bin/cobo task run rebuild-search production -- books
```

Tasks run from the project root with the development environment: in a project with a database, `DATABASE_URL` is the local development database, whatever your shell sets. Name `staging` or `production` after the task to run it against that database through `STAGING_DATABASE_URL` or `PRODUCTION_DATABASE_URL`, as for [`console`](#cobo-console). Each element of `command` and each extra argument is passed as a separate argument — no shell is involved.

## `cobo test`

```sh
bin/cobo test                 # crystal spec
bin/cobo test --prepare       # create/migrate the test database first
bin/cobo test spec/models -- --verbose
```

Runs `crystal spec` with `RUNCOBO_ENV=test`, and `DATABASE_URL` and `TEST_DATABASE_URL` set to the project's local test database (left unset in a project without a `sqlc.yaml`). The `spec/spec_helper.cr` that `cobo init` writes also sets `RUNCOBO_ENV=test` when it's unset, so plain `crystal spec` runs in the test environment too. With OpenAPI on, it adds `-Druncobo_test`, which checks requests and responses against the [OpenAPI declarations](/guide/openapi#checks).
