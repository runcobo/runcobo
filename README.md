<p align="center">
  <a href="https://runcobo.github.io/runcobo/">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="website/public/logo-wordmark-dark.svg">
      <img src="website/public/logo-wordmark.svg" alt="Runcobo" height="64">
    </picture>
  </a>
</p>

<p align="center"><b>Request to SQL. All typed.</b></p>

[![Crystal CI](https://github.com/runcobo/runcobo/actions/workflows/crystal.yml/badge.svg)](https://github.com/runcobo/runcobo/actions/workflows/crystal.yml)
[![Latest release](https://img.shields.io/github/release/runcobo/runcobo.svg?style=flat-square)](https://github.com/runcobo/runcobo/releases)
[![Docs](https://img.shields.io/badge/docs-online-blue.svg?style=flat-square)](https://runcobo.github.io/runcobo/)
[![API docs](https://img.shields.io/badge/api_docs-online-brightgreen.svg?style=flat-square)](https://runcobo.github.io/runcobo/api/)

**Rails-style productivity at compiled speed.** Runcobo is a batteries-included web
framework for [Crystal](https://crystal-lang.org). Write actions, Jbuilder views and plain
SQL the way you would in Rails, and ship one small, fast binary in which every type, from
the request to the SQL, is checked by the compiler.

- **Typed actions** — one short block per endpoint, with its route, its filters and a typed input contract. Your code gets typed values; bad input gets a structured `422` automatically.
- **Jbuilder views** — write JSON the way you do in Rails, and HTML with Water or ECR. Templates are compiled in, so a missing one fails the build, not a request.
- **Swagger UI from your code** — OpenAPI is generated from your actions, contracts and templates, with Swagger UI at `/docs`. Your API docs can't drift from your code.
- **Type-safe SQL** — write plain SQL and get typed Crystal methods for PostgreSQL, MySQL or SQLite. A misspelled column fails the build, not production.

**Documentation: <https://runcobo.github.io/runcobo/>**

## See it

One class holds an area's endpoints. Each endpoint has its contract and its template in files of their own:

```crystal
# src/actions/notes.cr
abstract class Notes < Blog::BaseAction
  post "/notes", :create_note do
    input = validate(CreateNoteContract) # input.title is a String
    render status_code: 201
  end
end
```

```crystal
# src/contracts/notes/create_note_contract.cr
class Notes::CreateNoteContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, max_size: 100
  end
end
```

```ruby
# src/views/notes/create_note.jbuilder
json.title input.title
```

```sh
bin/cobo dev
curl localhost:3000/notes -H 'Content-Type: application/json' -d '{"title":"Hello"}'
# 201 {"title":"Hello"}
curl localhost:3000/notes -H 'Content-Type: application/json' -d '{}'
# 422 {"errors":[{"source":"request","path":["title"],"code":"missing","params":{}}]}
```

Run `bin/cobo add openapi`, and the same endpoint shows up in Swagger UI at `/docs`, with its request body read from the contract and its response from the template.

Continue with the [Quick Start](https://runcobo.github.io/runcobo/guide/quick-start), then
[Project Structure](https://runcobo.github.io/runcobo/guide/project-structure) for how a full application is laid out.
[`examples/blog`](examples/blog) is a complete application with posts, comments, authentication,
JSON and HTML views and specs; the [tutorial](https://runcobo.github.io/runcobo/guide/example) walks through it.

## Small and fast

One native binary, with no VM or interpreter to warm up. Measured on the
[blog example](examples/blog), built with `--release`, with request logging on and the
server on a single CPU core (Crystal's default):

| | |
| --- | --- |
| Binary size | 2.2 MB |
| Startup time | ~10 ms |
| Idle memory | ~5 MB (~15 MB under load) |
| `GET /healthcheck` | ~120,000 requests/s |
| `GET /posts/1` (2 PostgreSQL queries and a Jbuilder view) | ~36,000 requests/s |
| `bin/cobo dev`, restart with no changes / rebuild after a save | ~0.2 s / ~2 s |

Apple M4 (macOS). Startup is timed from launch until the server accepts a connection;
throughput is measured with `ab -k` and 20 to 50 connections against PostgreSQL on the same
machine, with a pool of 20. Your numbers will differ; these show the order of magnitude.

## Coming from another framework?

Each cheat sheet puts the way you already know next to the Runcobo way:
[Rails](https://runcobo.github.io/runcobo/compare/rails) (plus a [migration guide](https://runcobo.github.io/runcobo/migrate/rails) and a [component map](https://runcobo.github.io/runcobo/migrate/rails-map)) ·
[Laravel](https://runcobo.github.io/runcobo/compare/laravel) ·
[FastAPI](https://runcobo.github.io/runcobo/compare/fastapi) ·
[Spring Boot](https://runcobo.github.io/runcobo/compare/spring-boot) ·
[Gin](https://runcobo.github.io/runcobo/compare/gin) ·
[Axum](https://runcobo.github.io/runcobo/compare/axum)

## All features

- **Typed input** — request contracts for path, query, form and JSON input; invalid requests get a structured `422` automatically.
- **OpenAPI and Swagger UI** — `cobo openapi` writes the documents from the actions, contracts and templates themselves, Swagger UI serves them at `/docs`, and the specs check responses against them.
- **Compile-time views** — Jbuilder (JSON), Water and ECR (HTML) templates, layouts and partials checked by the compiler.
- **SQL-first ORM** — [crsql](https://github.com/shootingfly/sqlc-gen-crystal) generates typed query methods from the SQL you write, for PostgreSQL, MySQL and SQLite.
- **Database toolchain** — local databases for PostgreSQL, MySQL and SQLite, SQL migrations with verified rollbacks, and commands that run migrations, seeds, consoles, scripts and tasks against staging or production.
- **Production-ready** — request IDs, structured logs, error handling with `rescue_from`, rate limits, a circuit breaker, uploads, static files, trusted proxies, TLS and graceful shutdown.
- **Sessions and cookies** — `session.set :user_id, user.id` and `session.get?(:user_id, Int64)` in an encrypted cookie, read only by actions that use it, with cross-site form submissions refused; `cookies.set` and `cookies.get?` for the rest.
- **Real-time** — server-sent events and WebSockets, with filters and validation before the connection opens.
- **Background jobs** — [Slate](https://github.com/runcobo/slate) keeps the queue in your own database, so a job enqueued in a transaction is stored only if it commits; `cobo add queue` sets up the worker and a dashboard at `/jobs`.
- **Translations** — `I18n.t` with plurals, date and number formats, and each request's language from `Accept-Language`; keys are checked at compile time.
- **One CLI, end to end** — `cobo` sets up the app, runs a dev server that rebuilds on save (and restarts in a fraction of a second when nothing changed), manages the database and migrations, opens a console, runs scripts, tasks and tests, generates code, and writes deploy scripts for systemd or Docker.

## Installation

Crystal >= 1.22.0 and < 2.0.0 is required. Create a project and add Runcobo to `shard.yml`:

```sh
crystal init app blog && cd blog
```

```yaml
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.6
```

Then install it, which also builds the `cobo` CLI, and set the project up:

```sh
shards install
bin/cobo init        # --database postgresql (default), mysql, sqlite or none
bin/cobo dev
```

See [Installation](https://runcobo.github.io/runcobo/guide/installation) for details.

## Common commands

```text
cobo init         Set up a project created by crystal init app
cobo dev          Prepare the database, run the server and restart it on changes
cobo routes       Print the application's route table
cobo db ...       Manage local databases and migrations
cobo generate     Generate typed queries (--check to verify them in CI)
cobo test         Run the specs against the test database
cobo console      Open an interactive Crystal console (add staging or production to use that database)
cobo runner FILE  Run a script with the app loaded
cobo task run     Run a task from runcobo.yml
cobo openapi      Write an OpenAPI document from actions, contracts and templates
cobo add openapi  Turn on OpenAPI documents
cobo add queue    Set up Slate background jobs: migrations, worker and the /jobs dashboard
cobo add deploy   Write scripts that deploy to your own server (--docker for containers)
```

See the [CLI reference](https://runcobo.github.io/runcobo/cli/) for every command and `runcobo.yml`.

## Documentation

- [Guide](https://runcobo.github.io/runcobo/guide/introduction) — actions, routing, contracts, views, translations, OpenAPI, database, server, real-time, background jobs, testing and deployment
- [CLI](https://runcobo.github.io/runcobo/cli/) — the `cobo` command and `runcobo.yml`
- [API reference](https://runcobo.github.io/runcobo/api/) — generated with `crystal docs`
- [Changelog](CHANGELOG.md)

The manual's source is in [`website/`](website); run `npm install && npm run docs:dev` there to preview it.

## Contributing

### Local development

The development branch requires Crystal >= 1.22.0 and < 2.0.0, with Shards
and Make installed. Automated checks run on Crystal 1.22.0, 1.22.3 and the latest release.
Dependencies, including request-validation and the crsql 1.1 generator from
`shootingfly/sqlc-gen-crystal`, install from public repositories. Generation uses sqlc
1.31.1; database tests use a dedicated PostgreSQL database.

```shell
git clone https://github.com/runcobo/runcobo.git
cd runcobo
make check
```

To develop against local clones of request-validation or crsql, create the
ignored `shard.override.yml` in the Runcobo root:

```yaml
dependencies:
  request_validation:
    path: ../request-validation
  crsql:
    path: ../sqlc-gen-crystal
```

Automated checks install the same public dependencies and need no repository
secrets, so pull requests from forks run the full checks.

`make check` installs dependencies, builds the framework and development generator, runs the specs, compiles the example application,
checks formatting in `src` and `spec`, builds `bin/cobo`, and checks its `--version` and `--help`
commands. It does not install anything into system directories. The same
command runs for pushes and pull requests targeting `main`. Automated checks
also run `make generate-check` and `make integration`; see the database example
for preparing the dedicated test database.

For individual tasks:

```shell
make build         # Build bin/cobo locally; also the default for make
make test          # Install dependencies and run specs
make examples-check # Compile the example applications without linking
make generate      # Regenerate the crsql example queries (requires sqlc)
make generate-check # Check generation against the committed file
make integration   # Run with DATABASE_URL pointing to runcobo_crsql_test
make format        # Apply formatting to src and spec
make format-check  # Check formatting without changing files
make help          # List development commands
```

Dependencies and the local dependency lock file (`shard.lock`) are ignored in
this library repository. Applications should commit their own lock files.

To install `cobo` and dbmate explicitly, use `make install`. The default
installation directory is `/usr/local/bin`; use an existing writable prefix
to avoid requiring elevated permissions:

```shell
make install INSTALL_DIR="$HOME/.local/bin"
```

Add that directory to your shell's command search path before running `cobo`.

### Submitting changes

1. Fork it (<https://github.com/runcobo/runcobo/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Write specs and run `make check` (use `make format` to apply formatting)
4. Commit your changes (`git commit -am 'Add some feature'`)
5. Push to the branch (`git push origin my-new-feature`)
6. Create a new Pull Request

## Contributors

- [Shootingfly](https://github.com/shootingfly) - creator and maintainer

## License

MIT — see [LICENSE](LICENSE).
