---
description: Know Gin? The same endpoint in both frameworks, what works differently in Runcobo, and a table of common jobs side by side.
---

# Runcobo for Gin Developers

Creating a post in both:

```go [Gin]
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

- **Input is checked in one call.** `validate` returns a typed object or answers with every error. There's no `err` to pass on.
- **SQL works the way sqlc does it.** `bin/cobo generate` runs sqlc on your named queries, so the files in `db/queries` will look familiar.
- **Commands and pieces come together.** Migrations, a dev server, jobs, OpenAPI and deploy scripts are part of the `cobo` tool.
- **You still ship one native binary.**

## Side by side

The jobs you already know in Gin, and how you do them here. For more of the Runcobo side, see the [Cheat Sheet](/guide/cheatsheet). Compared: Gin 1.12 on Go, Runcobo 3.7.

### Get going

| Task | Gin | Runcobo |
| --- | --- | --- |
| Create a project | `go mod init blog`, `go get github.com/gin-gonic/gin` | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | `go mod tidy` | `shards install` (also builds `bin/cobo`) |
| Run in development | `go run .`, or a watcher such as air | `bin/cobo dev` |
| List routes | Printed at startup in debug mode, or `router.Routes()` | `bin/cobo routes` |
| Run tests | `go test ./...` | `bin/cobo test` |
| Open a console | — | `bin/cobo console`, app loaded |

More: [Installation](/guide/installation) and [the `cobo` commands](/cli/).

### Take a request

| Task | Gin | Runcobo |
| --- | --- | --- |
| Declare a route | `r.GET("/posts/:id", showPost)` | `get "/posts/:id", :show_post do` |
| Read a path variable | `c.Param("id")`, a string | `required :id, Int64` in the contract |
| Read a query parameter | `c.DefaultQuery("page", "1")`, a string | `optional :page, Int32` in the contract |
| Read a JSON body | `c.ShouldBindJSON(&req)`, then check `err` | `input = validate(CreatePostContract)` |
| Required, not blank | `binding:"required"` | `required :title, String, filled: true` |
| Length | `binding:"max=200"` | `max_size: 200` |
| Cross-field check | `binding:"eqfield=Password"`, or a custom validator | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Ignored by default | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | Both are a `nil` pointer | `input.bio_present?` |
| When input is invalid | `ShouldBind*` returns an error; you pick the status | `422` with every error: `source`, `path`, `code`, `params` |

More: [Routing](/guide/routing) and [Contracts](/guide/contracts).

### Send a response

| Task | Gin | Runcobo |
| --- | --- | --- |
| Send JSON | `c.JSON(200, post)` | `render` (template) or `render_json(value)` |
| Set the status | The first argument of `c.JSON` | `status_code: 201` |
| Send no body | `c.Status(http.StatusNoContent)` | `render_empty status_code: 204` |
| Send a file | `c.FileAttachment(path, name)` | `render_file path, content_type:, filename:` |
| Shape the JSON | A response struct with `json` tags | A `.jbuilder` file named after the action |
| Render HTML | `html/template` via `r.LoadHTMLGlob` | ECR (`.ecr`) or Water (`.water`), compiled in |

More: [Responses](/guide/responses) and [Views](/guide/views).

### Around the endpoint

| Task | Gin | Runcobo |
| --- | --- | --- |
| Run code before an endpoint | Middleware: code before `c.Next()` | `before: authenticate` on an action |
| Stop the request | `c.AbortWithStatusJSON(...)` | Render, then `return byebye` |
| Protect a group of endpoints | `r.Group("/admin", auth)` | `before authenticate` at the top of the class |
| Map an exception to a status | `c.Error(err)`, mapped by a middleware that reads `c.Errors` | `rescue_from` in a base action |
| Middleware | `r.Use(...)` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | Pass structs by hand, or `c.Set` / `c.Get` | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Rate limiting | Not built in; a middleware around `golang.org/x/time/rate` | `rate_limit: {to: 10, within: 1.minute}` on an action |
| CORS | gin-contrib/cors | `Runcobo::CORSHandler.new(origins: [...])` |

More: [Filters](/guide/filters), [Error Handling](/guide/errors), [Server & Middleware](/guide/server) and [Security](/guide/security).

### Work with data

| Task | Gin | Runcobo |
| --- | --- | --- |
| Data access | sqlc, GORM or `database/sql` | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | sqlc `GetPost` → row and `sql.ErrNoRows` | `store.get_post?(id:)` → row or `nil` |
| Use a transaction | `db.BeginTx`, then `q.WithTx(tx)`, then `Commit` | `store.transaction do \|tx\| ... end` |
| Avoid N+1 queries | One query with `ANY(...)`, by hand | One query with `ANY(...)`, then `group_by` |
| Create a migration | The tool's create command, e.g. `goose create create_comments sql` | `bin/cobo db new create_comments` |
| Run migrations | A separate tool: goose, golang-migrate or dbmate | `bin/cobo db migrate` |
| Turn a page number into an offset | By hand | `Runcobo::Pagination.new(input.page, input.per_page)` |

More: [Database Access](/guide/database), [Migrations](/cli/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

### Go further

| Task | Gin | Runcobo |
| --- | --- | --- |
| Store a session | gin-contrib/sessions with a cookie store | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Queue a job | A library such as River (PostgreSQL) or Asynq (Redis) | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Enqueue in a transaction | River's `InsertTx`, or the outbox pattern | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Recurring jobs | The library's periodic jobs, or cron | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Translate | `localizer.Localize(&i18n.LocalizeConfig{MessageID: "PostsTitle"})` | `I18n.t("posts.title")` |
| OpenAPI document | swaggo/swag | Built in: `bin/cobo add openapi` |
| Swagger UI | gin-swagger handler | `/docs`, while OpenAPI is on |
| Server-sent events | `c.SSEvent(...)` inside `c.Stream` | `stream do \|events\| ... end` |
| WebSocket | A library such as gorilla/websocket | `ws "/chat/:room"` |
| Take an upload | `c.FormFile("file")` | `upload("file")` |

More: [Cookies & Sessions](/guide/cookies), [Background Jobs](/guide/jobs), [Translations](/guide/i18n), [OpenAPI](/guide/openapi), [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

### Test and ship

| Task | Gin | Runcobo |
| --- | --- | --- |
| Request test | `httptest.NewRecorder()` + `r.ServeHTTP(w, req)` | `dispatch("POST", "/posts", body, json_headers)` |
| Build for production | `go build` → one native binary | `crystal build src/main.cr --release` → one native binary |
| Container image | A small image with one binary | A small image with one binary |
| Deploy scripts | Your own | `bin/cobo add deploy`, or `--docker` |

More: [Testing](/guide/testing) and [Deployment](/guide/deployment).
