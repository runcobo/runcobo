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

Runcobo is a compiled web framework for [Crystal](https://crystal-lang.org), typed from the request to the SQL.
Each endpoint is one action class that declares its route, validates its input
against a typed contract and renders its response, with the contract and
template beside it in the same folder.

**Documentation: <https://runcobo.github.io/runcobo/>**

## Features

- **Typed input** — request contracts for path, query, form and JSON input; invalid requests get a structured `422` automatically.
- **OpenAPI documents** — `cobo openapi` writes them from the actions, contracts and templates themselves, and the specs check responses against them.
- **Compile-time views** — Jbuilder (JSON), Water and ECR (HTML) templates, layouts and partials checked by the compiler.
- **SQL-first ORM** — [crsql](https://github.com/shootingfly/sqlc-gen-crystal) generates typed query methods from the SQL you write, for PostgreSQL, MySQL and SQLite.
- **Database toolchain** — local databases for PostgreSQL, MySQL and SQLite, SQL migrations with verified rollbacks, and commands that run migrations, seeds, consoles, scripts and tasks against staging or production.
- **Production server** — request IDs, structured logging, error handling with `rescue_from`, rate limits, a circuit breaker, uploads, static files, trusted proxies, TLS and graceful shutdown.
- **Sessions and cookies** — `session.set :user_id, user.id` and `session.get?(:user_id, Int64)` in an encrypted cookie, read only by actions that use it, with cross-site form submissions refused; `cookies.set` and `cookies.get?` for the rest.
- **Real-time** — server-sent events and WebSockets, with filters and validation before the connection opens.
- **Background jobs** — [Slate](https://github.com/runcobo/slate) keeps the queue in your own database, so a job enqueued in a transaction is stored only if it commits; `cobo add queue` sets up the worker and a dashboard at `/jobs`.
- **Translations** — `I18n.t` with plurals, date and number formats, and each request's language from `Accept-Language`; keys are checked at compile time.
- **One CLI** — `cobo` runs the dev server, database, console, scripts, tasks, tests and code generation, and writes deployment scripts.

## Installation

Crystal >= 1.22.0 and < 2.0.0 is required. Create a project and add Runcobo to `shard.yml`:

```sh
crystal init app blog && cd blog
```

```yaml
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.5
```

Then install it, which also builds the `cobo` CLI, and set the project up:

```sh
shards install
bin/cobo init        # --database postgresql (default), mysql, sqlite or none
bin/cobo dev
```

See [Installation](https://runcobo.github.io/runcobo/guide/installation) for details.

## Example

Each endpoint is an action, its contract and its template, side by side in one business area:

```crystal
# src/actions/notes/create_note_contract.cr
class Notes::CreateNoteContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, max_size: 100
  end
end
```

```crystal
# src/actions/notes/create_note.cr
class Notes::CreateNote < Blog::BaseAction
  post "/notes"

  call do
    input = validate(CreateNoteContract)
    render status_code: 201
  end
end
```

```ruby
# src/actions/notes/create_note.jbuilder
json.title input.title
```

```sh
bin/cobo dev
curl localhost:3000/notes -H 'Content-Type: application/json' -d '{"title":"Hello"}'
# {"title":"Hello"}
```

Continue with the [Quick Start](https://runcobo.github.io/runcobo/guide/quick-start), then
[Project Structure](https://runcobo.github.io/runcobo/guide/project-structure) for how a full application is laid out.
[`examples/blog`](examples/blog) is a complete application with posts, comments, authentication,
JSON and HTML views and specs; the [tutorial](https://runcobo.github.io/runcobo/guide/example) walks through it.

Coming from Rails? Start with the [migration guide](https://runcobo.github.io/runcobo/migrate/rails),
the [cheat sheet](https://runcobo.github.io/runcobo/compare/rails) and the
[component map](https://runcobo.github.io/runcobo/migrate/rails-map). There are also cheat sheets for
[Spring Boot](https://runcobo.github.io/runcobo/compare/spring-boot),
[FastAPI](https://runcobo.github.io/runcobo/compare/fastapi),
[Gin](https://runcobo.github.io/runcobo/compare/gin),
[Laravel](https://runcobo.github.io/runcobo/compare/laravel) and
[Axum](https://runcobo.github.io/runcobo/compare/axum).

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
