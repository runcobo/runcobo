---
description: Axum → Runcobo, section by section. Find the Axum way you know and read the Runcobo way next to it.
outline: [2, 2]
---

# Axum → Runcobo Cheat Sheet

Every row is one job, the Axum way and the Runcobo way. Sections follow the [Runcobo Cheat Sheet](/guide/cheatsheet), so the two pages line up. Compared: Axum 0.8 with Tokio, tower-http and sqlx, Runcobo 3.6.

## New project

| Task | Axum | Runcobo |
| --- | --- | --- |
| Create | `cargo new blog`, `cargo add axum tokio` | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | `cargo build` | `shards install` (also builds `bin/cobo`) |
| Pick a database | Add sqlx with a database feature | `bin/cobo init` (PostgreSQL), or `--database mysql`, `sqlite`, `none` |
| Run in development | `cargo run`, or a watcher such as cargo-watch | `bin/cobo dev` |

See [Installation](/guide/installation).

## Commands

| Task | Axum | Runcobo |
| --- | --- | --- |
| Run and restart on change | A watcher such as cargo-watch | `bin/cobo dev` |
| List routes | — | `bin/cobo routes` |
| Run tests | `cargo test` | `bin/cobo test` |
| Migrate | `sqlx migrate run` | `bin/cobo db migrate` |
| Generate data-access code | — (`sqlx::query!` checks SQL at compile time) | `bin/cobo generate` |
| Open a console | — | `bin/cobo console`, app loaded |
| Run a script with the app | A second binary in `src/bin/` | `bin/cobo runner FILE` |
| Run a project task | A binary in `src/bin/`, or a `cargo xtask` | `bin/cobo task run NAME`, from `runcobo.yml` |

See the [CLI reference](/cli/).

## An endpoint's files

| Task | Axum | Runcobo |
| --- | --- | --- |
| Group code | Your own modules | By business area: `src/actions/posts.cr` |
| One endpoint | An `async fn` handler | `post "/posts", :create_post do` in that file |
| Its input | A `Deserialize` struct | `src/contracts/posts/create_post_contract.cr` |
| Its JSON | A `Serialize` struct | `src/views/posts/create_post.jbuilder` |
| Wiring | `Router::new().route(...)` in `main` | `require "./actions/**"` and `"./contracts/**"` in `src/app.cr` |

See [Project Structure](/guide/project-structure).

## Action

| Task | Axum | Runcobo |
| --- | --- | --- |
| Handle a request | `async fn create_post(...)` passed to `post(...)` | `post "/posts", :create_post do ... end` in `Posts` |
| Read typed input | `Json(req): Json<CreatePost>` | `input = validate(CreatePostContract)` |
| Read a header | `headers: HeaderMap`, then `headers.get("x-key")` | `request.headers["X-Key"]?` |
| Raw body | `body: Bytes` or `String` | `raw_body` |
| Get a service | `State(state): State<AppState>` | `store` and other methods on the base action |
| Request ID | tower-http `SetRequestIdLayer` | `request.request_id`, also sent as `X-Request-Id` |
| Full URL | `OriginalUri` and the `Host` header | `request.url`, with the scheme and host from trusted proxies |

```rust
// Axum
async fn create_post(
    State(state): State<AppState>,
    Json(req): Json<CreatePost>,
) -> Result<(StatusCode, Json<Post>), AppError> {
    let post = sqlx::query_as!(Post,
        "INSERT INTO posts (title, body) VALUES ($1, $2) RETURNING *",
        req.title, req.body)
        .fetch_one(&state.db).await?;
    Ok((StatusCode::CREATED, Json(post)))
}
```

```crystal
# Runcobo
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201   # → create_post.jbuilder
  end
end
```

See [Actions](/guide/actions).

## Routes

| Task | Axum | Runcobo |
| --- | --- | --- |
| Declare | `.route("/posts/{id}", get(show_post))` | `get "/posts/:id", :show_post do` |
| Other methods | `post`, `put`, `patch`, `delete`, `options`, `head` | `post`, `put`, `patch`, `delete`, `options`, `head` |
| Prefix | `Router::new().nest("/posts", posts_router)` | Write the full path on each action |
| Path variable | `Path(id): Path<i64>` | `required :id, Int64` in the contract |
| Query parameter | `Query(p): Query<Params>` | `optional :page, Int32` in the contract |
| WebSocket | `WebSocketUpgrade` (`ws` feature) | `ws "/chat/:room"` |
| Health check | Add your own route | `GET /healthcheck`, built in |

See [Routing](/guide/routing).

## Contract

| Task | Axum | Runcobo |
| --- | --- | --- |
| Declare input | A `Deserialize` struct, plus a crate such as validator or garde | `schema do ... end` in a `RequestValidation::Contract` |
| Required, not blank | A `String` field, plus `#[validate(length(min = 1))]` | `required :title, String, filled: true` |
| Length | `#[validate(length(max = 200))]` | `max_size: 200` |
| Number range | `#[validate(range(min = 1, max = 100))]` | `gteq: 1, lteq: 100` |
| Fixed values | An `enum` with serde renames | `allowed_values: ["newest", "oldest"]` |
| Optional | `Option<String>` | `optional :title, String` → `String?` |
| Nested object | A nested struct, with `#[validate(nested)]` | `required :shipping, AddressContract` |
| Cross-field check | `#[validate(schema(function = "..."))]` | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Ignored by default; `#[serde(deny_unknown_fields)]` rejects them | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | `Option<Option<T>>` with a custom deserializer | `input.bio_present?` |
| On failure | `Json` rejects bad types with `422`, bad JSON with `400`, wrong type header with `415`; rule checks are yours | `422` with every error: `source`, `path`, `code`, `params` |
| Custom error body | Your own extractor, or map `JsonRejection` | Override `render_validation_errors` in the base action |

See [Request Contracts](/guide/contracts).

## Responses

| Task | Axum | Runcobo |
| --- | --- | --- |
| JSON | `Json(post)` | `render` (template) or `render_json(value)` |
| Status | `(StatusCode::CREATED, Json(post))` | `status_code: 201` |
| Text | Return `"pong"` | `render_plain "pong"` |
| File | `ServeFile` from tower-http, or a body with headers | `render_file path, content_type:, filename:` |
| Redirect | `Redirect::to("/posts")` | `redirect "/posts"` |
| No body | `StatusCode::NO_CONTENT` | `render_empty status_code: 204` |
| Header | Return `(headers, body)`, or `AppendHeaders` | `response.headers[...]`, before rendering |

See [Responses](/guide/responses).

## Filters

| Task | Axum | Runcobo |
| --- | --- | --- |
| Run before handlers | `middleware::from_fn(auth)`, or an extractor | `before: authenticate` on an action |
| Run after | Code after `next.run(req).await` | `after: record_view` on an action |
| Stop the request | Return a response instead of calling `next` | Render, then `return byebye` |
| Protect a group | `.route_layer(...)` on a nested router | `before authenticate` at the top of the class |
| Exempt one endpoint | Put it on another router | `skip: authenticate` on the action |

See [Filters](/guide/filters).

## SQL queries

| Task | Axum | Runcobo |
| --- | --- | --- |
| Data access | sqlx, SeaORM or Diesel | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | sqlx `fetch_optional` → `Option<Post>` | `store.get_post?(id:)` → row or `nil` |
| Must exist | `fetch_one` returns `RowNotFound` | `store.get_post(id:)` raises if missing |
| Custom query | `sqlx::query_as!` inline, checked against a live database or offline data | `-- name: ListPosts :many`, checked by `bin/cobo generate` |
| Rows changed | `execute(...)` → `rows_affected()` | `:execrows` → `Int64` |
| Transaction | `pool.begin()`, then `tx.commit()` | `store.transaction do \|tx\| ... end` |
| N+1 | One query with `ANY(...)`, by hand | One query with `ANY(...)`, then `group_by` |
| SQL log | `tracing`, at the sqlx target | `Runcobo::QueryLog.observer` |

See [Database Access](/guide/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

## Migrations

| Task | Axum | Runcobo |
| --- | --- | --- |
| Tool | `sqlx migrate`, or refinery | dbmate, through `bin/cobo db` |
| File | `migrations/<version>_create_comments.up.sql` and `.down.sql` | `db/migrations/20261204093547_create_comments.sql` |
| New migration | `sqlx migrate add -r create_comments` | `bin/cobo db new create_comments` |
| Rollback | `sqlx migrate revert` | `-- migrate:down` in the same file; `bin/cobo db rollback` |
| Status | `sqlx migrate info` | `bin/cobo db status` |
| Check rollbacks | — | `bin/cobo db verify` |

See [Migrations](/cli/database).

## Templates

| Task | Axum | Runcobo |
| --- | --- | --- |
| JSON shape | A `Serialize` struct with serde attributes | A `.jbuilder` file named after the action |
| Reuse a shape | A shared struct | `json.partial! "posts/partials/post", post: post` |
| HTML | Askama (compiled) or minijinja | ECR (`.ecr`) or Water (`.water`), compiled in |
| HTML partial | Askama `{% include %}` | `<%= partial "posts/partials/post" %>`, sees the template's variables |
| Escape HTML | Askama escapes by default | Water escapes text; in ECR write `<%= h(post.title) %>` |
| Layout | Askama `{% extends %}` | `layout "application"` and `yield_content` |
| Missing template | Compile error with Askama | Compile error |

See [Views](/guide/views).

## I18n

| Task | Axum | Runcobo |
| --- | --- | --- |
| Declare locales | Not built in; a crate such as rust-i18n or Fluent | `Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])` |
| Files | `locales/*.yml` (rust-i18n) or `.ftl` files (Fluent) | `config/locales/app.<locale>.yml` |
| Translate | `t!("posts.title")` (rust-i18n) | `I18n.t("posts.title")` |
| Arguments | Filled at runtime | `%{author}` named, checked at compile time |
| Plurals | Fluent selectors, or by hand | `zero`/`one`/`other` keys + `count:` |
| Pick the locale | Read `Accept-Language` in middleware or an extractor | `I18n.locale = request.preferred_locale(...)` in a `before` filter |
| Missing key | Depends on the crate; often the key at runtime | Compile error |

See [Translations (I18n)](/guide/i18n).

## Background jobs

| Task | Axum | Runcobo |
| --- | --- | --- |
| Run later, in memory | `tokio::spawn` | — |
| Durable queue | A crate such as apalis | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Define a job | The crate's job type | `class X < Slate::Job` with `def perform(post_id : Int64)` |
| Enqueue in a transaction | Outbox pattern, by hand | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Delay | The crate's schedule option | `Job.set(wait: 10.minutes).enqueue(...)` |
| Retries | The crate's retry layer | `retry 5`, `retry_on`, `discard_on` |
| Recurring | A cron crate, or system cron | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Run workers | A second binary, or a Tokio task | `bin/cobo runner src/worker.cr`, or inside the web process |
| Dashboard | Your own | `/jobs`, mounted by `bin/cobo add queue` |

See [Background Jobs](/guide/jobs).

## Pagination

| Task | Axum | Runcobo |
| --- | --- | --- |
| Read page input | `Query<Pagination>` | `optional :page, Int32` + `optional :per_page, Int32` |
| Query | `LIMIT $1 OFFSET $2` in your query | `store.list_posts(row_limit:, row_offset:)` |
| Offset math | By hand | `Runcobo::Pagination.new(input.page, input.per_page)` |
| Cursor pages | By hand | `Runcobo::CursorPagination.new(input.cursor, input.per_page)`, then `cursor.get?(:id, Int64)` and `cursor.next(rows) { \|row\| {id: row.id} }` |
| Total | A `COUNT(*)` query | A `COUNT(*)` query |

See [Pagination](/guide/pagination).

## OpenAPI

| Task | Axum | Runcobo |
| --- | --- | --- |
| Library | utoipa | Built in: `bin/cobo add openapi` |
| Generate | `#[derive(OpenApi)]`, at compile time | `bin/cobo openapi`, no app or database needed |
| Describe a field | `#[derive(ToSchema)]` + `#[schema(example = ...)]` | `field :title, desc: "...", eg: "..."` in an `openapi` block |
| Describe an endpoint | `#[utoipa::path(...)]` on the handler | `summary "..."` in the action's `openapi` block |
| Swagger UI | utoipa-swagger-ui | `/docs`, while OpenAPI is on |

See [OpenAPI Documents](/guide/openapi).

## Cookies and signed tokens

| Task | Axum | Runcobo |
| --- | --- | --- |
| Session | `PrivateCookieJar` from axum-extra, or tower-sessions | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Set a cookie | Return `jar.add(Cookie::new(...))` | `cookies.set :name, value` |
| Read a cookie | `jar.get("name")` from axum-extra's `CookieJar` | `cookies.get?(:name)`, or `cookies.encrypted.get?(:name)` |
| Signed token | `SignedCookieJar`, or JWT | `Runcobo::MessageVerifier#generate` / `verify?` |
| Encrypted token | Your own | `Runcobo::MessageEncryptor` |

See [Cookies & Sessions](/guide/cookies).

## Security

| Task | Axum | Runcobo |
| --- | --- | --- |
| Authentication | An extractor or middleware you write | A `before` filter on a base action |
| CORS | tower-http `CorsLayer` | `Runcobo::CORSHandler.new(origins: [...])` |
| CSRF | Not built in | Automatic when an action uses `session` on a non-GET request; otherwise check `Origin` in a `before` filter |
| Security headers | tower-http `SetResponseHeaderLayer` | Set them in a `before` filter |
| Behind a proxy | Read forwarded headers yourself | `Runcobo::ProxyConfig.new(trusted_proxies: [...])` |
| Rate limiting | Not built in; the tower_governor crate | `rate_limit: {to: 10, within: 1.minute}` on an action |

See [Security](/guide/security).

## Server

| Task | Axum | Runcobo |
| --- | --- | --- |
| Server | hyper on Tokio, `axum::serve(listener, app)` | Crystal's `HTTP::Server`, `Runcobo.start` |
| Port | `TcpListener::bind("0.0.0.0:8080")` | `PORT=8080`, or `Runcobo.start(port: 8080)` |
| Middleware | Tower layers, `.layer(...)` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | `.with_state(state)` + `State<T>` | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Map an exception to a status | An error enum with `impl IntoResponse`, returned with `?` | `rescue_from` in a base action |
| Unhandled error | An `IntoResponse` error type; tower-http `CatchPanicLayer` | `Runcobo::ErrorHandler`, optionally with a block |
| Failing service | Not built in; a crate, or your own counter | `Runcobo::CircuitBreaker.new("payments").call { ... }` |
| Static files | tower-http `ServeDir` | `Runcobo::StaticFiles.new("/assets", directory: "public")` |
| Log level | `tracing-subscriber` + `RUST_LOG` | `Log.setup_from_env` + `LOG_LEVEL` |

See [Server & Middleware](/guide/server).

## Real-time and uploads

| Task | Axum | Runcobo |
| --- | --- | --- |
| Server-sent events | `Sse::new(stream)` | `stream do \|events\| ... end` |
| WebSocket | `WebSocketUpgrade` + `on_upgrade` | `websocket do \|socket\| ... end` on a `ws` route |
| Upload | `Multipart` (`multipart` feature) | `upload("file")` |
| Size limit | `DefaultBodyLimit` | Override `max_request_body_size` on the action |

See [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

## Configuration and deployment

| Task | Axum | Runcobo |
| --- | --- | --- |
| Settings | Environment variables, or a crate such as config | Environment variables; `runcobo.yml` for `cobo` |
| Secrets | Environment variables | Environment variables |
| Build | `cargo build --release` → one native binary | `crystal build src/main.cr --release` → one native binary |
| Container | A small image with one binary | A small image with one binary |
| Deploy scripts | Your own | `bin/cobo add deploy`, or `--docker` |
| Migrate in production | `sqlx migrate run`, or `sqlx::migrate!` at startup | `bin/cobo db migrate production` |
| Console or task in production | The binary, with production settings | `bin/cobo console production`, `bin/cobo task run NAME production` |

See [Deployment](/guide/deployment).

## Testing

| Task | Axum | Runcobo |
| --- | --- | --- |
| Request test | `app.oneshot(Request::builder()...)` (tower `ServiceExt`) | `dispatch("POST", "/posts", body, json_headers)` |
| Full app | The same, on the full router | `dispatch` through `Blog::RouteHandler`, with `TEST_STORE` |
| Test database | `#[sqlx::test]` | `bin/cobo test --prepare` |
| Jobs | The crate's test helpers | `Slate::Testing.capture` |

See [Testing](/guide/testing).
