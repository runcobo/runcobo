---
description: Gin → Runcobo, section by section. Find the Gin way you know and read the Runcobo way next to it.
outline: [2, 2]
---

# Gin → Runcobo Cheat Sheet

Every row is one job, the Gin way and the Runcobo way. Sections follow the [Runcobo Cheat Sheet](/guide/cheatsheet), so the two pages line up. Compared: Gin 1.12 on Go, Runcobo 3.6.

## New project

| Task | Gin | Runcobo |
| --- | --- | --- |
| Create | `go mod init blog`, `go get github.com/gin-gonic/gin` | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | `go mod tidy` | `shards install` (also builds `bin/cobo`) |
| Pick a database | Add a driver, and sqlc or GORM | `bin/cobo init` (PostgreSQL), or `--database mysql`, `sqlite`, `none` |
| Run in development | `go run .`, or a watcher such as air | `bin/cobo dev` |

See [Installation](/guide/installation).

## Commands

| Task | Gin | Runcobo |
| --- | --- | --- |
| Run and restart on change | A watcher such as air | `bin/cobo dev` |
| List routes | Printed at startup in debug mode, or `router.Routes()` | `bin/cobo routes` |
| Run tests | `go test ./...` | `bin/cobo test` |
| Migrate | A separate tool: goose, golang-migrate or dbmate | `bin/cobo db migrate` |
| Generate data-access code | `sqlc generate`, if you use sqlc | `bin/cobo generate` |
| Open a console | — | `bin/cobo console`, app loaded |
| Run a script with the app | A second `main` package | `bin/cobo runner FILE` |
| Run a project task | A Makefile target, or a second `main` package | `bin/cobo task run NAME`, from `runcobo.yml` |

See the [CLI reference](/cli/).

## An endpoint's files

| Task | Gin | Runcobo |
| --- | --- | --- |
| Group code | Your own packages | By business area: `src/actions/posts.cr` |
| One endpoint | A `func(c *gin.Context)` handler | `post "/posts", :create_post do` in that file |
| Its input | A struct with `binding` tags | `src/contracts/posts/create_post_contract.cr` |
| Its JSON | A struct with `json` tags | `src/views/posts/create_post.jbuilder` |
| Wiring | `r.POST("/posts", createPost)` in `main` | `require "./actions/**"` and `"./contracts/**"` in `src/app.cr` |

See [Project Structure](/guide/project-structure).

## Action

| Task | Gin | Runcobo |
| --- | --- | --- |
| Handle a request | A handler registered with `r.POST` | `post "/posts", :create_post do ... end` in `Posts` |
| Read typed input | `c.ShouldBindJSON(&req)`, then check `err` | `input = validate(CreatePostContract)` |
| Read a header | `c.GetHeader("X-Key")` | `request.headers["X-Key"]?` |
| Raw body | `c.GetRawData()` | `raw_body` |
| Get a service | A closure or struct field holding the dependency | `store` and other methods on the base action |
| Request ID | The requestid middleware from gin-contrib | `request.request_id`, also sent as `X-Request-Id` |
| Full URL | Build it from `c.Request.Host` and `c.Request.URL` | `request.url`, with the scheme and host from trusted proxies |

```go
// Gin
func (h *Handler) CreatePost(c *gin.Context) {
    var req CreatePostRequest
    if err := c.ShouldBindJSON(&req); err != nil {
        c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
        return
    }
    post, err := h.q.CreatePost(c, db.CreatePostParams{Title: req.Title, Body: req.Body})
    if err != nil {
        c.JSON(http.StatusInternalServerError, gin.H{"error": "internal"})
        return
    }
    c.JSON(http.StatusCreated, post)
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

| Task | Gin | Runcobo |
| --- | --- | --- |
| Declare | `r.GET("/posts/:id", showPost)` | `get "/posts/:id", :show_post do` |
| Other methods | `POST`, `PUT`, `PATCH`, `DELETE`, `OPTIONS`, `HEAD` | `post`, `put`, `patch`, `delete`, `options`, `head` |
| Prefix | `r.Group("/posts")` | Write the full path on each action |
| Path variable | `c.Param("id")`, a string | `required :id, Int64` in the contract |
| Query parameter | `c.DefaultQuery("page", "1")`, a string | `optional :page, Int32` in the contract |
| WebSocket | A library such as gorilla/websocket | `ws "/chat/:room"` |
| Health check | Add your own route | `GET /healthcheck`, built in |

See [Routing](/guide/routing).

## Contract

| Task | Gin | Runcobo |
| --- | --- | --- |
| Declare input | A struct with `binding` tags (go-playground/validator) | `schema do ... end` in a `RequestValidation::Contract` |
| Required, not blank | `binding:"required"` | `required :title, String, filled: true` |
| Length | `binding:"max=200"` | `max_size: 200` |
| Number range | `binding:"gte=1,lte=100"` | `gteq: 1, lteq: 100` |
| Fixed values | `binding:"oneof=newest oldest"` | `allowed_values: ["newest", "oldest"]` |
| Optional | A pointer field, `*string` | `optional :title, String` → `String?` |
| Nested object | A nested struct, with `binding:"required"` | `required :shipping, AddressContract` |
| Cross-field check | `binding:"eqfield=Password"`, or a custom validator | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Ignored by default | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | Both are a `nil` pointer | `input.bio_present?` |
| On failure | `ShouldBind*` returns an error; you pick the status | `422` with every error: `source`, `path`, `code`, `params` |
| Custom error body | Map `validator.ValidationErrors` yourself | Override `render_validation_errors` in the base action |

See [Request Contracts](/guide/contracts).

## Responses

| Task | Gin | Runcobo |
| --- | --- | --- |
| JSON | `c.JSON(200, post)` | `render` (template) or `render_json(value)` |
| Status | The first argument of `c.JSON` | `status_code: 201` |
| Text | `c.String(200, "pong")` | `render_plain "pong"` |
| File | `c.FileAttachment(path, name)` | `render_file path, content_type:, filename:` |
| Redirect | `c.Redirect(http.StatusFound, "/posts")` | `redirect "/posts"` |
| No body | `c.Status(http.StatusNoContent)` | `render_empty status_code: 204` |
| Header | `c.Header(...)` | `response.headers[...]`, before rendering |

See [Responses](/guide/responses).

## Filters

| Task | Gin | Runcobo |
| --- | --- | --- |
| Run before handlers | Middleware: code before `c.Next()` | `before: authenticate` on an action |
| Run after | Code after `c.Next()` | `after: record_view` on an action |
| Stop the request | `c.AbortWithStatusJSON(...)` | Render, then `return byebye` |
| Protect a group | `r.Group("/admin", auth)` | `before authenticate` at the top of the class |
| Exempt one endpoint | Register it outside the group | `skip: authenticate` on the action |

See [Filters](/guide/filters).

## SQL queries

| Task | Gin | Runcobo |
| --- | --- | --- |
| Data access | sqlc, GORM or `database/sql` | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | sqlc `GetPost` → row and `sql.ErrNoRows` | `store.get_post?(id:)` → row or `nil` |
| Must exist | Check `errors.Is(err, sql.ErrNoRows)` | `store.get_post(id:)` raises if missing |
| Custom query | `-- name: ListPosts :many` in sqlc | `-- name: ListPosts :many`, checked by `bin/cobo generate` |
| Rows changed | sqlc `:execrows` | `:execrows` → `Int64` |
| Transaction | `db.BeginTx`, then `q.WithTx(tx)`, then `Commit` | `store.transaction do \|tx\| ... end` |
| N+1 | One query with `ANY(...)`, by hand | One query with `ANY(...)`, then `group_by` |
| SQL log | A driver tracer | `Runcobo::QueryLog.observer` |

See [Database Access](/guide/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

## Migrations

| Task | Gin | Runcobo |
| --- | --- | --- |
| Tool | goose, golang-migrate or dbmate | dbmate, through `bin/cobo db` |
| File | Depends on the tool | `db/migrations/20261204093547_create_comments.sql` |
| New migration | The tool's create command, e.g. `goose create create_comments sql` | `bin/cobo db new create_comments` |
| Rollback | The tool's down migration | `-- migrate:down` in the same file; `bin/cobo db rollback` |
| Status | The tool's status command | `bin/cobo db status` |
| Check rollbacks | — | `bin/cobo db verify` |

See [Migrations](/cli/database).

## Templates

| Task | Gin | Runcobo |
| --- | --- | --- |
| JSON shape | A response struct with `json` tags | A `.jbuilder` file named after the action |
| Reuse a shape | A shared struct | `json.partial! "posts/partials/post", post: post` |
| HTML | `html/template` via `r.LoadHTMLGlob` | ECR (`.ecr`) or Water (`.water`), compiled in |
| HTML partial | A named `template` in `html/template` | `<%= partial "posts/partials/post" %>`, sees the template's variables |
| Escape HTML | `html/template` escapes by context | Water escapes text; in ECR write `<%= h(post.title) %>` |
| Layout | `define` and `block` in `html/template` | `layout "application"` and `yield_content` |
| Missing template | Error at load or request time | Compile error |

See [Views](/guide/views).

## I18n

| Task | Gin | Runcobo |
| --- | --- | --- |
| Declare locales | Not built in; go-i18n `i18n.NewBundle(language.English)` | `Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])` |
| Files | `active.<locale>.toml` | `config/locales/app.<locale>.yml` |
| Translate | `localizer.Localize(&i18n.LocalizeConfig{MessageID: "PostsTitle"})` | `I18n.t("posts.title")` |
| Arguments | `TemplateData`, filled at runtime | `%{author}` named, checked at compile time |
| Plurals | `PluralCount` with CLDR forms | `zero`/`one`/`other` keys + `count:` |
| Pick the locale | `i18n.NewLocalizer(bundle, c.GetHeader("Accept-Language"))` | `I18n.locale = request.preferred_locale(...)` in a `before` filter |
| Missing key | Error at runtime | Compile error |

See [Translations (I18n)](/guide/i18n).

## Background jobs

| Task | Gin | Runcobo |
| --- | --- | --- |
| Run later, in memory | A goroutine | — |
| Durable queue | A library such as River (PostgreSQL) or Asynq (Redis) | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Define a job | The library's worker type | `class X < Slate::Job` with `def perform(post_id : Int64)` |
| Enqueue in a transaction | River's `InsertTx`, or the outbox pattern | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Delay | The library's scheduled-at option | `Job.set(wait: 10.minutes).enqueue(...)` |
| Retries | The library's max attempts | `retry 5`, `retry_on`, `discard_on` |
| Recurring | The library's periodic jobs, or cron | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Run workers | A second binary, or the same process | `bin/cobo runner src/worker.cr`, or inside the web process |
| Dashboard | River UI, or Asynqmon for Asynq | `/jobs`, mounted by `bin/cobo add queue` |

See [Background Jobs](/guide/jobs).

## Pagination

| Task | Gin | Runcobo |
| --- | --- | --- |
| Read page input | `c.ShouldBindQuery(&p)` | `optional :page, Int32` + `optional :per_page, Int32` |
| Query | `LIMIT $1 OFFSET $2` in your query | `store.list_posts(row_limit:, row_offset:)` |
| Offset math | By hand | `Runcobo::Pagination.new(input.page, input.per_page)` |
| Cursor pages | By hand | `Runcobo::CursorPagination.new(input.cursor, input.per_page)`, then `cursor.get?(:id, Int64)` and `cursor.next(rows) { \|row\| {id: row.id} }` |
| Total | A `COUNT(*)` query | A `COUNT(*)` query |

See [Pagination](/guide/pagination).

## OpenAPI

| Task | Gin | Runcobo |
| --- | --- | --- |
| Library | swaggo/swag | Built in: `bin/cobo add openapi` |
| Generate | `swag init`, from comments | `bin/cobo openapi`, no app or database needed |
| Describe a field | `example:"..."` struct tag, or a comment | `field :title, desc: "...", eg: "..."` in an `openapi` block |
| Describe an endpoint | `// @Summary ...` comment | `summary "..."` in the action's `openapi` block |
| Swagger UI | gin-swagger handler | `/docs`, while OpenAPI is on |

See [OpenAPI Documents](/guide/openapi).

## Cookies and signed tokens

| Task | Gin | Runcobo |
| --- | --- | --- |
| Session | gin-contrib/sessions with a cookie store | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Set a cookie | `c.SetCookie(...)` | `cookies.set :name, value` |
| Read a cookie | `c.Cookie("name")` | `cookies.get?(:name)`, or `cookies.encrypted.get?(:name)` |
| Signed token | Your own HMAC, or JWT | `Runcobo::MessageVerifier#generate` / `verify?` |
| Encrypted token | Your own | `Runcobo::MessageEncryptor` |

See [Cookies & Sessions](/guide/cookies).

## Security

| Task | Gin | Runcobo |
| --- | --- | --- |
| Authentication | Your own middleware, or a JWT middleware | A `before` filter on a base action |
| CORS | gin-contrib/cors | `Runcobo::CORSHandler.new(origins: [...])` |
| CSRF | Not built in | Automatic when an action uses `session` on a non-GET request; otherwise check `Origin` in a `before` filter |
| Security headers | Your own middleware, or gin-contrib/secure | Set them in a `before` filter |
| Behind a proxy | `r.SetTrustedProxies([...])`; trusts all by default | `Runcobo::ProxyConfig.new(trusted_proxies: [...])` |
| Rate limiting | Not built in; a middleware around `golang.org/x/time/rate` | `rate_limit: {to: 10, within: 1.minute}` on an action |

See [Security](/guide/security).

## Server

| Task | Gin | Runcobo |
| --- | --- | --- |
| Server | Go's `net/http`, `r.Run()` | Crystal's `HTTP::Server`, `Runcobo.start` |
| Port | `r.Run(":8080")` | `PORT=8080`, or `Runcobo.start(port: 8080)` |
| Middleware | `r.Use(...)` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | Pass structs by hand, or `c.Set` / `c.Get` | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Map an exception to a status | `c.Error(err)`, mapped by a middleware that reads `c.Errors` | `rescue_from` in a base action |
| Unhandled error | `gin.Recovery()`, or `gin.CustomRecovery` | `Runcobo::ErrorHandler`, optionally with a block |
| Failing service | Not built in; a package such as sony/gobreaker | `Runcobo::CircuitBreaker.new("payments").call { ... }` |
| Static files | `r.Static("/assets", "./public")` | `Runcobo::StaticFiles.new("/assets", directory: "public")` |
| Log level | `gin.SetMode(gin.ReleaseMode)` + your logger | `Log.setup_from_env` + `LOG_LEVEL` |

See [Server & Middleware](/guide/server).

## Real-time and uploads

| Task | Gin | Runcobo |
| --- | --- | --- |
| Server-sent events | `c.SSEvent(...)` inside `c.Stream` | `stream do \|events\| ... end` |
| WebSocket | A library such as gorilla/websocket | `websocket do \|socket\| ... end` on a `ws` route |
| Upload | `c.FormFile("file")` | `upload("file")` |
| Size limit | `http.MaxBytesReader`; `r.MaxMultipartMemory` only sets memory use | Override `max_request_body_size` on the action |

See [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

## Configuration and deployment

| Task | Gin | Runcobo |
| --- | --- | --- |
| Settings | Environment variables, or a library such as Viper | Environment variables; `runcobo.yml` for `cobo` |
| Secrets | Environment variables | Environment variables |
| Build | `go build` → one native binary | `crystal build src/main.cr --release` → one native binary |
| Container | A small image with one binary | A small image with one binary |
| Deploy scripts | Your own | `bin/cobo add deploy`, or `--docker` |
| Migrate in production | Run the migration tool | `bin/cobo db migrate production` |
| Console or task in production | The second binary, with production settings | `bin/cobo console production`, `bin/cobo task run NAME production` |

See [Deployment](/guide/deployment).

## Testing

| Task | Gin | Runcobo |
| --- | --- | --- |
| Request test | `httptest.NewRecorder()` + `r.ServeHTTP(w, req)` | `dispatch("POST", "/posts", body, json_headers)` |
| Full app | The same, on the full router | `dispatch` through `Blog::RouteHandler`, with `TEST_STORE` |
| Test database | Your own, or testcontainers-go | `bin/cobo test --prepare` |
| Jobs | The library's test helpers | `Slate::Testing.capture` |

See [Testing](/guide/testing).
