# Changelog

## 3.7.1 - 2026-12-25

### Changed

- The class of an area is a plain class, `class Posts < Blog::BaseAction`, without
  `abstract`. A route that no action answers is still a compile error.

## 3.7.0 - 2026-12-23

### Added

- Several actions in one class, each written as one call with a name:
  `get "/posts/:id", :show_post do ... end` in `abstract class Posts` defines the
  action `Posts::ShowPost`. `before:`, `after:`, `skip:` and `rate_limit:` apply to
  one action, and `openapi :show_post do ... end` below it documents it. An action
  can still be a class of its own. See Actions.
- A `before`, `after`, `skip`, `rate_limit` or `rescue_from` written below the
  actions of its class is a compile error, because those actions wouldn't get it.
- A route without a name in an `abstract class`, such as `get "/up"` in
  `abstract class Health`, is a compile error, because no action answers it.

### Changed

- Contracts live in `src/contracts/<area>/` and templates in `src/views/<area>/`,
  with layouts in `src/views/layouts/`, instead of beside their actions.
  `cobo init` writes this layout, and `render` looks in `src/views`. See Project
  Structure.

### Fixed

- `json.partial!` compiles, and `cobo openapi` documents Jbuilder templates, when
  `Runcobo.views` sets `engine: :water` or `:ecr`.

## 3.6.0 - 2026-12-21

### Added

- Jobs keep the request's ID and locale. With Slate 0.4, a job's log lines
  carry the `request_id` of the request that enqueued it, and the `src/jobs/job.cr`
  that `cobo add queue` writes captures `I18n.locale` and runs each job in it.
  `cobo add queue` and the docs add Slate `~> 0.4.0`. See Background Jobs.
- `request.url` is the full address the client asked for, query string
  included, with the scheme and host from trusted proxies.
- Actions have `response`, like `request`: `response.headers["ETag"] = etag`
  instead of `context.response.headers[...]`.
- `Runcobo::CursorPagination` pages by cursor (keyset) instead of `OFFSET`,
  sorted on one column or several: `cursor.get?(:id, Int64)` reads the
  previous page's last values for the query, and `cursor.next(rows) { ... }`
  writes the next cursor. A cursor it can't read is a `422`. See Pagination.
- Actions have `session` and `cookies`. `session.set :user_id, user.id` and
  `session.get?(:user_id, Int64)` keep typed values in one encrypted cookie;
  `cookies.set`, `get?`, `delete`, `clear` and `cookies.encrypted` handle the
  rest. Both are read on first use and written only when changed. A non-GET
  request that uses `session` is checked with `Sec-Fetch-Site` (or `Origin`),
  and a cross-site one gets a `403`. They use `SESSION_SECRET`;
  `Runcobo.session expires_in:` changes the 14-day default. See Cookies &
  Sessions.
- `<%= partial "posts/partials/post" %>` renders an ECR partial from the view
  root; it sees the template's variables.
- `Runcobo::CircuitBreaker` stops calling a failing service: after
  `failures` errors in a row `call` raises `CircuitBreaker::Open` until
  `cool_down` has passed, then lets one call through to try again. See Errors.
- `render engine: :ecr` renders Crystal's ECR templates (`.ecr`) as HTML,
  with layouts that print the page with `<%= yield_content %>`. Actions get
  `h(value)` to escape HTML, since ECR prints values as they are.
- `rate_limit to: 10, within: 1.minute` limits how often a client may call an
  action, by `request.remote_ip` or a `by:` expression, with `name:` for more
  than one limit. A request over it gets `rate_limited`, a `429` with
  `Retry-After` that actions can override, and that the OpenAPI checks in
  specs don't ask you to declare. A request whose `by:` value is nil isn't
  counted. Counts are kept in memory per process, and start from zero in every
  spec example. See Security.
- `cobo task run NAME`, `cobo runner FILE`, `cobo console`, `cobo db seed` and
  `cobo db console` take `staging` or `production` to run against that database
  through `STAGING_DATABASE_URL` or `PRODUCTION_DATABASE_URL`, from a machine
  with Crystal.
- `cobo db new NAME` writes `db/migrations/<UTC time>_NAME.sql` with empty
  `migrate:up` and `migrate:down` sections.

### Changed

- `cobo dev` starts the previous build instead of compiling again when nothing
  it was built from has changed: the project's files, each shard's files,
  the Crystal compiler and the environment. A restart without changes takes
  well under a second instead of a full build.
- `cobo dev` runs `seed_command` only when it creates the development
  database, as Rails' `db:prepare` does, instead of on every start; a seed
  script such as `crystal run src/seed.cr` compiled the application a second
  time on each start. `cobo db prepare` seeds a development database it creates
  the same way. Run `cobo db seed` to load the seeds again; if migrating or
  seeding a new database fails, the error says so.
- The welcome page shows in development only, whenever no action answers
  `GET /`, instead of only while the application has no routes; in production
  `GET /` without an action is always a `404`. `RUNCOBO_ENV` names the
  environment: `cobo dev` sets `development`, `cobo test` sets `test`, and
  `cobo task`, `runner`, `console` and `db seed` set the one they run in. Unset,
  it is `development`, and the startup log, which now names the environment,
  warns about it. **Set `RUNCOBO_ENV=production` on existing deployments**:
  the systemd units and Dockerfile that `cobo add deploy` writes now set it,
  but files written before are not updated. A staging server adds
  `RUNCOBO_ENV=staging` to `shared/production.env`. Applications read it with
  `Runcobo.env`, `Runcobo.development?`, `test?`, `staging?`, `production?`,
  `local?` (development or test) and `env_set?`. The `spec/spec_helper.cr`
  that `cobo init` writes sets `RUNCOBO_ENV=test` when it's unset, so plain
  `crystal spec` runs in the test environment; add the line to existing
  projects. See Server.
- The welcome page and the docs home page link to the Cheat Sheet and ask for a
  star on GitHub.
- `cobo init` writes `secret_environment: SESSION_SECRET` to `runcobo.yml`, so
  `cobo dev` sets the secret that `session` and `cookies` need.
- `cobo db rollback production` is allowed.
- `EncryptedCookie#read?` sees a value written earlier in the same request,
  and a deleted one reads as `nil`.
- Swagger UI at `/docs` is in every build while OpenAPI is on, production
  included; `cobo dev` no longer adds `-Druncobo_dev`, and the deploy scripts
  ship `config/openapi/` and `swagger/`.
- `cobo add queue` stamps the migrations it copies with UTC time, like
  `cobo db new` and dbmate. The docs and the blog example use realistic
  migration times instead of `…000001`-style names.

### Fixed

- `cobo dev` rebuilds when `.ecr` templates or translation files under
  `config/locales/` change; translations are compiled in, so editing them used
  to need a manual restart.

## 3.5.0 - 2026-12-20

### Added

- `cobo add queue` sets up Slate's dashboard at `/jobs`. It writes
  `src/jobs/dashboard.cr` and adds `App::JobsDashboard.handler(store)` before
  the route handler in `src/main.cr`, or prints the line to add when
  `src/main.cr` no longer looks the way `cobo init` wrote it. The dashboard
  signs in with `SLATE_WEB_USER` and `SLATE_WEB_PASSWORD` and answers `403`
  until both are set.

### Changed

- `cobo add queue` and the docs add Slate `~> 0.3.0`, the first release with
  the dashboard.

## 3.4.0 - 2026-12-19

### Added

- `contract_input` and `validation_issues` are the two steps of `validate` an
  action can override: where the input comes from (a
  `RequestValidation::Input` is validated as JSON) and how contract errors
  become issues. Overriding them keeps body limits, `render_validation_errors`
  and the OpenAPI checks in specs, which overriding `validate` skipped.
- `cobo add queue` also writes `src/jobs/job.cr`: an `App::Job` base class that
  holds the store and an `App::Worker` whose `build_job` gives it to each job.
  `src/worker.cr` opens the generated store and passes that worker to Slate.
- `rescue_from Error, with: handler` maps exceptions raised in an action's
  filters or `call` to a response, through a method of the action. Handlers
  are inherited; the subclass's and the most recently declared come first.
  Exceptions without a handler still reach `Runcobo::ErrorHandler`, and
  `rescue_from Exception` doesn't compile. A handled exception is logged at
  `debug`, or at `error` when the handler leaves a `5xx`. See Error Handling.

### Changed

- `Runcobo::ErrorHandler` logs the status its block responded with instead of
  always `status=500`.
- Requires request_validation 1.2, so contracts can use constants and `items:`
  constraints. `cobo add queue` adds Slate `~> 0.2.0`. `cobo generate` builds
  crsql 1.1, whose generated module adds `unique_violation?`, `deadlock?` and
  `lock_timeout?`.

## 3.3.0 - 2026-12-19

### Added

- `cobo add queue` sets up background jobs from the
  [Slate](https://github.com/runcobo/slate) shard: it copies the
  installed shard's migrations for the project's engine and writes
  `src/worker.cr`. See the Background Jobs guide.

## 3.2.0 - 2026-12-16

### Upgrading from 3.1.6

- **Run `shards update`.** Runcobo now depends on
  [Rosetta](https://github.com/wout/rosetta) `~> 1.1` for translations.
- Runcobo defines the top-level `I18n` module, so the crystal-i18n shard can no
  longer be used in the same application.
- Nothing else changes until you add `Runcobo.i18n(default: :en)` to
  `src/app.cr` and translation files to `config/locales/`; every request runs
  in `en` meanwhile.
- **`continue`, `render_jbuilder` and `render_water` are removed.** Delete
  `continue` at the end of filters, and replace `render_jbuilder "posts/show"`
  with `render "posts/show", engine: :jbuilder` (`engine: :water` for
  `render_water`). Code that still uses them fails to compile.

### Removed

- `continue` in filters: a filter that doesn't return `byebye` already lets the
  request go on.
- `render_jbuilder` and `render_water`: use `render "path/name", engine:
  :jbuilder` (or `:water`), which resolves a name containing `/` from the view
  root the same way.

### Features

- Translations are built in: `Runcobo.i18n(default:, available:, fallbacks:,
  plural_rules:)` declares the languages in `src/app.cr` (`cobo init` writes it,
  with `config/locales/app.en.yml` and `rosetta.en.yml`), and `I18n.t("full.key",
  name: ..., count: ...)`, `I18n.l_date`, `I18n.l_time` and `I18n.l_number`
  translate and format in actions, templates, scripts and workers. Keys,
  languages, interpolation arguments and plural forms are checked at compile
  time, as are `Runcobo.i18n`'s arguments; relative keys and Rosetta's own
  annotations are compile errors. Every request starts in the default
  language; set `I18n.locale` in a `before` filter to choose another.
- `request.preferred_locale(available, default:)` picks the best supported
  language for the request's `Accept-Language` header: by quality, then by
  shorter prefixes (`en-US` → `en`); a bare `zh` matches `zh-CN`, `zh-TW` does
  not.
- `Runcobo::MessageVerifier` signs and `Runcobo::MessageEncryptor`
  (AES-256-GCM) encrypts strings for clients to hand back: session cookies,
  password-reset links, signed URLs. Every token has a required `purpose` and
  an optional `expires_in`; `verify?`/`decrypt?` return `nil` for a changed,
  expired or mismatched token and `verify`/`decrypt` raise
  `Runcobo::InvalidMessage`. Secrets must be at least 32 bytes, and
  `old_secrets:` rotates them.
- `Runcobo::EncryptedCookie` declares a cookie once — name, secret, lifetime —
  and reads, writes and deletes it with `read?`, `write` and `delete`. The
  value is encrypted with `MessageEncryptor` using the cookie's name as its
  purpose; `expires_in` sets both `Max-Age` and the value's expiry; the cookie
  is `HttpOnly`, `SameSite=Lax` and `Secure` over HTTPS; `delete` matches the
  path and domain; and `write` raises for cookies over 4 KB.
- `Runcobo::QueryLog` logs database queries. Pass
  `observer: Runcobo::QueryLog.observer(Blog::Store)` to `Store.open` (new
  projects from `cobo init` do): each request's access log line gains
  `queries=N db_ms=X`, each query is logged by name at `debug` level under
  `runcobo.query`, and a query run 10 or more times in one request is logged
  as a `repeated_query` warning (`QueryLog.repeat_threshold`, `nil` to turn
  it off). SQL and arguments are never logged.
- `Runcobo::CORSHandler` answers CORS requests from listed origins (exact
  strings, regular expressions or `"*"`): it answers preflight requests itself,
  adds `Vary: Origin`, and refuses credentials with `"*"` and origins with a
  path or trailing slash.

### Fixes

- `ErrorHandler` keeps `Access-Control-*` and `Vary` headers when it replaces
  a failed response with a `500`, so browsers report the error instead of a
  CORS failure.

## 3.1.6 - 2026-12-12

### Upgrading from 3.1.5

- **Run `shards update`.** Runcobo now needs request_validation `~> 1.1` and
  jbuilder `1.2.0`, which add contract metadata, contract arrays and template
  `openapi` blocks.
- OpenAPI stays off until you run `cobo add openapi`, and `openapi` blocks never
  run while serving requests.

### Features

- `cobo openapi` writes an OpenAPI 3.1 document from routes, contracts and
  Jbuilder templates, without tests or a database; `cobo add openapi` turns it
  on with `config/openapi/openapi.yml`. Actions and contracts describe the
  interface in an `openapi do ... end` block after their code, and templates
  declare their public structure in an `openapi` block at the end, which is
  removed from the rendering code. Conventions supply the contract, parameter
  locations, the default response, 422, tags and operation IDs. Requires the
  matching request_validation (contract metadata, contract arrays) and
  jbuilder (template declarations) releases.
- `cobo openapi` checks the declarations against the code before writing:
  declared template fields must be written by the template, contract docs
  must name schema fields, `enum:` must match `allowed_values`, examples must
  fit their fields, `upload` names must match `file` declarations, and
  repeating a convention is an error. Missing descriptions and examples,
  undocumented templates and fields with several descriptions are listed, and
  fail with `strict: true`. Errors name the file and line and suggest a fix.
  `--check` fails in CI on a failed check or an outdated document, and
  `--explain OPERATION_ID` shows where each part of an operation comes from.
  Documents carry request and response examples built from `eg:`, and
  `x-apifox-orders`, `x-apifox-enum` and `x-apifox-folder` (`apifox: false`
  turns them off). With OpenAPI on, `cobo test` compiles specs with
  `-Druncobo_test` and fails the run when a rendered template, response
  status, parameter location, uploaded file or validated contract differs
  from the declarations. `cobo add openapi` appends an OpenAPI section to an
  existing `AGENTS.md`.
- OpenAPI documents in several languages: each locale after the first in
  `locales` is written from `config/openapi/locales/<locale>.yml`, whose
  entries keep the source they translate so changed texts are listed, and
  `cobo openapi --extract LOCALE` appends the missing entries. `documents`
  splits operations into several documents by path prefix or
  `document :name`; each document can set its own `info`, `servers`,
  `error_response`, `default_responses` and `headers`, names its components
  on its own, and an empty main document isn't written. `version: 3.0.3`
  writes OpenAPI 3.0.3 and `format: yaml` writes YAML.
- With OpenAPI on, `cobo dev` serves Swagger UI at `/docs` from a build with
  `-Druncobo_dev`; other builds don't contain it. `cobo openapi --vendor-ui`
  saves the Swagger UI assets to `swagger/ui/` for use without the CDN.
- `cobo init` writes an `AGENTS.md` for coding agents: the commands, how
  actions validate input and halt in filters, how Jbuilder templates differ
  from Rails, and the migration and query workflow. An existing `AGENTS.md`
  is kept.
- `cobo add deploy [--docker]` writes shell scripts in `deploy/` for deploying
  to your own server. Releases live in `releases/` with a `current` link, as
  with Capistrano; two web processes run behind nginx and restart one at a
  time after a health check, so deploys don't drop requests. Workers listed in
  `deploy/config.sh` run as their own services. Each deploy runs
  `cobo db migrate production` first and stops if it fails, a release that
  doesn't start is replaced by the previous one, and `deploy/rollback.sh`
  returns to an earlier release. The default mode cross-compiles locally and
  links on the server under systemd; `--docker` builds an image locally and
  loads it on the server without a registry.

## 3.1.5 - 2026-12-05

### Upgrading from 3.1.4

- **`read_input` is removed.** Delete `before read_input` from your base
  action. The body is read and checked (size `413`, media type `415`, JSON
  `400`/`422`) the first time `validate`, `upload`, `uploads` or `raw_body`
  needs it. An action that never reads its input now ignores a malformed body
  instead of rejecting it.
- **`raw_body` reads the body on first use**, within `max_request_body_size`,
  so it works in `before` filters without `read_input`. It's still `nil` for
  multipart bodies.
- **`GET` and `HEAD` bodies are read.** `validate` now reads a JSON or form body
  on every method, with the same rules as `POST`.
- **`cobo init` creates no endpoint.** A new application shows a welcome page at
  `/` until it declares a route; with a database, `spec/store_spec.cr` checks
  the connection.

### Features

- Server-sent events: `stream do |events| ... end` in an action, with
  heartbeats, `events.wait`, `events.on_close` and disconnect detection.
- WebSockets: declare `ws "/path"` and accept with `websocket do |socket| ... end`.
  `before` filters and `validate` run before the handshake.
- Open event streams and WebSockets are closed on shutdown (WebSockets with
  `1001 Going Away`) instead of holding it up until `shutdown_timeout`.
- `require "runcobo/testing"` adds `Runcobo::Testing.serve`, `EventSource` and
  `WebSocketClient` for specs against a real server.
- A welcome page at `/` for new applications, shown only while the application
  has no routes of its own.
- The startup log shows a clickable URL, such as `http://localhost:3000`.
- `examples/blog`, a complete application with posts, comments, authentication,
  JSON and HTML views and specs, replaces `examples/crsql`.

### Fixes

- The startup log reports the port the system chose when the server is started
  with port `0`.

## 3.1.4 - 2026-12-03

### Upgrading from 3.1.3

This release changes several APIs and `cobo` commands. Update applications as follows.

- **Filters** are `before`, `after` and `skip`. Replace `before_request` with
  `before`; `before`, `after` and `skip` keep their names. Skipping a filter that
  isn't declared is now a compile error. The module is `Runcobo::Filters`
  (previously `Runcobo::Pipe`).
- **Input** is read with `validate(Contract)` inside `call`. The `url`, `query`,
  `form` and `json` declarations and their `input`, `url_input`, `query_input`,
  `form_input` and `json_input` accessors are removed. Validation errors always
  report `source: "request"`.
- **Views** default to `src/actions`, with layouts in `src/actions/layouts`.
  Without a `Runcobo.views` call, they are registered automatically, so a
  `Runcobo.views "src/actions"` line can be deleted. Projects that keep templates
  in `src/views` must call `Runcobo.views "src/views"` or move them.
- **Database engine** comes from `engine` in `sqlc.yaml`. A project without
  `sqlc.yaml` has no database: `cobo dev` and `cobo test` set no `DATABASE_URL`,
  and `cobo db` asks for the file.
- **PostgreSQL** databases live on a server you run. `cobo db start` and
  `cobo db stop` and the project cluster in `.local/postgres` are removed. The
  default URL is `postgresql://postgres@127.0.0.1:5432/<prefix>_development`;
  `database_user` and `database_port` in `runcobo.yml` are optional overrides.
  To keep using an existing project cluster, start it yourself with
  `pg_ctl -D .local/postgres start` and keep its user and port in `runcobo.yml`.
- **Migrations** must use dbmate's `-- migrate:up` and `-- migrate:down`
  sections in one file. Separate rollback files in `db/rollbacks` and the
  `rollback_directory` setting are removed.
- **`cobo dev`** builds and runs `src/main.cr`; the `server_command` setting is
  removed.

### Features

- `shards install` builds `cobo` into the application's `bin/cobo`. The
  postinstall script only compiles the installed source and downloads nothing;
  skip it with `shards install --skip-postinstall --skip-executables`.
- `cobo init [--database postgresql|mysql|sqlite|none]` turns a project created
  by `crystal init app` into a Runcobo application with a home endpoint, specs,
  `runcobo.yml` and, with a database, `sqlc.yaml`, the driver and generated
  queries.
- `cobo db`, `cobo dev` and `cobo test` support MySQL and SQLite, including
  `db verify` and `db snapshot`. MySQL uses a server you run, SQLite keeps files
  in `.local/sqlite/`, and MySQL deployment URLs get `tls=true` unless they set
  `tls`. The migration lock remains PostgreSQL-only.
- `cobo dev` watches `.cr`, `.jbuilder` and `.water` files under `src/` and
  `shard.lock`, rebuilds on changes and swaps in the new server only after a
  successful build, so a broken edit keeps the previous version running.
- Jbuilder partials work without any view configuration.

### Fixes

- A subclass's own filters run when it inherits its `call` block from a parent
  action.
- `cobo db migrate`, `db prepare` and `db status` report an empty migrations
  directory instead of failing in dbmate, so a new project can start before its
  first migration.

## 3.1.3 - 2026-11-30

### Fixes

- Read up to 256 KiB of a request body that the handlers left unread, as Go's
  net/http does, before the response is sent. Clients that send the whole body
  before reading the response, such as Ruby's Net::HTTP, now receive early
  responses like 401 or 415 instead of a connection reset, and the connection
  stays reusable. Larger unread bodies get `Connection: close`.

## 3.1.2 - 2026-11-30

### Fixes

- Percent-decode route parameters after matching the raw path. For example,
  `/users/%E5%BC%A0%E4%B8%89` now gives `张三`, and an encoded `%2F` stays
  inside its parameter. Applications that decoded route parameters themselves
  should remove that step to avoid decoding twice.
- Ignore multipart parts with an empty filename and an empty body in `upload`
  and `uploads`. Browsers send these for file inputs with no selection, so a
  required upload now reports `missing`, and an unselected input beside a real
  file is no longer a duplicate.

## 3.1.1 - 2026-11-30

### Fixes

- Installing Runcobo as a dependency no longer runs a postinstall script or
  downloads dbmate, so library-only projects install without `curl` or network
  access to dbmate releases. The first database command downloads the pinned
  dbmate into `.local/runcobo/dbmate/` when neither `runcobo-dbmate` nor
  `dbmate` is installed.

## 3.1.0 - 2026-11-30

### Upgrading from 3.0

- The command-line tool is now `cobo` instead of `runcobo`. Replace `runcobo
  routes` with `cobo routes` in scripts; `make build` and `make install` now
  produce `bin/cobo`. The `routes` output is a table with method, path and
  action columns.
- Runcobo now installs from public repositories only. Remove any SSH access
  that was configured only for request-validation or crsql.

### Commands

- Add `cobo dev`, `cobo db`, `cobo generate` and `cobo crsql` for development
  servers, databases, migrations and typed query generation.
- Manage migrations with the bundled dbmate, including `staging` and
  `production` targets for `cobo db migrate`, `db status` and `db wait`.
- Load application routes from `src/app.cr` or a custom entry and render them
  as a table with color control.

### Request handling

- Add `Runcobo::ErrorHandler` to the default handlers. Unhandled exceptions
  before headers are sent now return a 500 response that keeps `X-Request-Id`,
  are logged once, and can be rendered in an application-specific format.
- Remove request-owned upload files after the whole handler chain, including
  requests that a middleware ends before an action runs.

### Dependencies

- Require request-validation `~> 1.0` from the public
  `shootingfly/request-validation` repository.
- Generate queries with crsql `~> 1.0` from the public
  `shootingfly/sqlc-gen-crystal` repository.

## 3.0.0 - 2026-11-21

### Breaking changes

- Require Crystal >= 1.22.0 and < 2.0.0.
- Replace legacy parameter declarations with typed request-validation contracts.
- Preserve native structured-body types and explicit parameter decoding modes.
- Use unified template configuration and action-relative rendering conventions.

### Request handling

- Validate nested contracts, arrays and schema field constraints.
- Share request parsing and body limits across native contract entry points.
- Support temporary streamed uploads and atomic file persistence.
- Mount static directories with path containment and cache handling.
- Resolve request base addresses and client addresses through explicit trusted
  proxy configuration; provider-specific headers are opt-in.
- Add configurable pagination with consistent query and in-memory offsets.

### Rendering and server lifecycle

- Support explicit partial locals and native nested values through jbuilder.
- Add explicit empty responses and custom handler/action dependency injection.
- Validate paired server certificates and parse boolean server configuration.
- Preserve opaque request identifiers and report original exception chains.
- Drain in-flight requests during graceful shutdown before releasing resources.

### Dependencies

- Pin jbuilder to release 1.1.0.
- Pin private request-validation to release 0.1.0; authorized repository access
  is required for installation. Its source is not redistributed by Runcobo.
- Keep crsql as a development-only generator; applications have no runtime
  dependency on crsql, sqlc or Go.
