# Changelog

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
