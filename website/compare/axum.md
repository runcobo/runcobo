---
description: Know Axum? The same endpoint in both frameworks, what works differently in Runcobo, and a table of common jobs side by side.
---

# Runcobo for Axum Developers

Creating a post in both:

```rust [Axum]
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

```crystal [Runcobo]
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post do
    input = validate(CreatePostContract)   # invalid input gets a 422 here
    post = store.create_post(title: input.title, body: input.body)
    render status_code: 201                # src/views/posts/create_post.jbuilder
  end
end
```

The rules for `title` and `body` are in the contract, `src/contracts/posts/create_post_contract.cr`. The [Quick Start](/guide/quick-start) builds an app like this from nothing.

## What's different

- **One contract replaces the extractors.** It covers the path, the query and the body, with types and rules in one place.
- **Errors are exceptions.** Lookups return `nil` when a row is missing; anything unexpected is raised and mapped with `rescue_from`, with no error type to return.
- **SQL is still checked before you run the app.** Queries live in `.sql` files, and `bin/cobo generate` checks them against your migrations, with no database running.
- **You still ship one native binary,** from a language with a garbage collector: no lifetimes and no borrow checker.

## Side by side

The jobs you already know in Axum, and how you do them here. For more of the Runcobo side, see the [Cheat Sheet](/guide/cheatsheet). Compared: Axum 0.8 with Tokio, tower-http and sqlx, Runcobo 3.7.

### Get going

| Task | Axum | Runcobo |
| --- | --- | --- |
| Create a project | `cargo new blog`, `cargo add axum tokio` | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | `cargo build` | `shards install` (also builds `bin/cobo`) |
| Run in development | `cargo run`, or a watcher such as cargo-watch | `bin/cobo dev` |
| List routes | — | `bin/cobo routes` |
| Run tests | `cargo test` | `bin/cobo test` |
| Open a console | — | `bin/cobo console`, app loaded |

More: [Installation](/guide/installation) and [the `cobo` commands](/cli/).

### Take a request

| Task | Axum | Runcobo |
| --- | --- | --- |
| Declare a route | `.route("/posts/{id}", get(show_post))` | `get "/posts/:id", :show_post do` |
| Read a path variable | `Path(id): Path<i64>` | `required :id, Int64` in the contract |
| Read a query parameter | `Query(p): Query<Params>` | `optional :page, Int32` in the contract |
| Read a JSON body | `Json(req): Json<CreatePost>` | `input = validate(CreatePostContract)` |
| Required, not blank | A `String` field, plus `#[validate(length(min = 1))]` | `required :title, String, filled: true` |
| Length | `#[validate(length(max = 200))]` | `max_size: 200` |
| Cross-field check | `#[validate(schema(function = "..."))]` | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Ignored by default; `#[serde(deny_unknown_fields)]` rejects them | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | `Option<Option<T>>` with a custom deserializer | `input.bio_present?` |
| When input is invalid | `Json` rejects bad types with `422`, bad JSON with `400`, wrong type header with `415`; rule checks are yours | `422` with every error: `source`, `path`, `code`, `params` |

More: [Routing](/guide/routing) and [Contracts](/guide/contracts).

### Send a response

| Task | Axum | Runcobo |
| --- | --- | --- |
| Send JSON | `Json(post)` | `render` (template) or `render_json(value)` |
| Set the status | `(StatusCode::CREATED, Json(post))` | `status_code: 201` |
| Send no body | `StatusCode::NO_CONTENT` | `render_empty status_code: 204` |
| Send a file | `ServeFile` from tower-http, or a body with headers | `render_file path, content_type:, filename:` |
| Shape the JSON | A `Serialize` struct with serde attributes | A `.jbuilder` file named after the action |
| Render HTML | Askama (compiled) or minijinja | ECR (`.ecr`) or Water (`.water`), compiled in |

More: [Responses](/guide/responses) and [Views](/guide/views).

### Around the endpoint

| Task | Axum | Runcobo |
| --- | --- | --- |
| Run code before an endpoint | `middleware::from_fn(auth)`, or an extractor | `before: authenticate` on an action |
| Stop the request | Return a response instead of calling `next` | Render, then `return byebye` |
| Protect a group of endpoints | `.route_layer(...)` on a nested router | `before authenticate` at the top of the class |
| Map an exception to a status | An error enum with `impl IntoResponse`, returned with `?` | `rescue_from` in a base action |
| Middleware | Tower layers, `.layer(...)` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | `.with_state(state)` + `State<T>` | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Rate limiting | Not built in; the tower_governor crate | `rate_limit: {to: 10, within: 1.minute}` on an action |
| CORS | tower-http `CorsLayer` | `Runcobo::CORSHandler.new(origins: [...])` |

More: [Filters](/guide/filters), [Error Handling](/guide/errors), [Server & Middleware](/guide/server) and [Security](/guide/security).

### Work with data

| Task | Axum | Runcobo |
| --- | --- | --- |
| Data access | sqlx, SeaORM or Diesel | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | sqlx `fetch_optional` → `Option<Post>` | `store.get_post?(id:)` → row or `nil` |
| Use a transaction | `pool.begin()`, then `tx.commit()` | `store.transaction do \|tx\| ... end` |
| Avoid N+1 queries | One query with `ANY(...)`, by hand | One query with `ANY(...)`, then `group_by` |
| Create a migration | `sqlx migrate add -r create_comments` | `bin/cobo db new create_comments` |
| Run migrations | `sqlx migrate run` | `bin/cobo db migrate` |
| Turn a page number into an offset | By hand | `Runcobo::Pagination.new(input.page, input.per_page)` |

More: [Database Access](/guide/database), [Migrations](/cli/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

### Go further

| Task | Axum | Runcobo |
| --- | --- | --- |
| Store a session | `PrivateCookieJar` from axum-extra, or tower-sessions | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Queue a job | A crate such as apalis | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Enqueue in a transaction | Outbox pattern, by hand | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Recurring jobs | A cron crate, or system cron | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Translate | `t!("posts.title")` (rust-i18n) | `I18n.t("posts.title")` |
| OpenAPI document | utoipa | Built in: `bin/cobo add openapi` |
| Swagger UI | utoipa-swagger-ui | `/docs`, while OpenAPI is on |
| Server-sent events | `Sse::new(stream)` | `stream do \|events\| ... end` |
| WebSocket | `WebSocketUpgrade` (`ws` feature) | `ws "/chat/:room"` |
| Take an upload | `Multipart` (`multipart` feature) | `upload("file")` |

More: [Cookies & Sessions](/guide/cookies), [Background Jobs](/guide/jobs), [Translations](/guide/i18n), [OpenAPI](/guide/openapi), [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

### Test and ship

| Task | Axum | Runcobo |
| --- | --- | --- |
| Request test | `app.oneshot(Request::builder()...)` (tower `ServiceExt`) | `dispatch("POST", "/posts", body, json_headers)` |
| Build for production | `cargo build --release` → one native binary | `crystal build src/main.cr --release` → one native binary |
| Container image | A small image with one binary | A small image with one binary |
| Deploy scripts | Your own | `bin/cobo add deploy`, or `--docker` |

More: [Testing](/guide/testing) and [Deployment](/guide/deployment).
