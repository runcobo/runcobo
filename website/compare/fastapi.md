---
description: FastAPI → Runcobo, section by section. Find the FastAPI way you know and read the Runcobo way next to it.
outline: [2, 2]
---

# FastAPI → Runcobo Cheat Sheet

Every row is one job, the FastAPI way and the Runcobo way. Sections follow the [Runcobo Cheat Sheet](/guide/cheatsheet), so the two pages line up. Compared: FastAPI 0.16x with Pydantic 2, SQLAlchemy 2 and Alembic, Runcobo 3.6.

## New project

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Create | A folder with `main.py` | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | `pip install "fastapi[standard]"` in a virtualenv | `shards install` (also builds `bin/cobo`) |
| Pick a database | Add SQLAlchemy or SQLModel and a driver | `bin/cobo init` (PostgreSQL), or `--database mysql`, `sqlite`, `none` |
| Run in development | `fastapi dev main.py` | `bin/cobo dev` |

See [Installation](/guide/installation).

## Commands

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Run and restart on change | `fastapi dev main.py` | `bin/cobo dev` |
| List routes | Read `/docs`, or loop over `app.routes` | `bin/cobo routes` |
| Run tests | `pytest` | `bin/cobo test` |
| Migrate | `alembic upgrade head` | `bin/cobo db migrate` |
| Generate data-access code | — (ORM models are written by hand) | `bin/cobo generate` |
| Open a console | `python`, then import your modules | `bin/cobo console`, app loaded |
| Run a script with the app | `python script.py` importing your app | `bin/cobo runner FILE` |
| Run a project task | A script, or a Typer or Click command | `bin/cobo task run NAME`, from `runcobo.yml` |

See the [CLI reference](/cli/).

## An endpoint's files

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Group code | `APIRouter` modules | By business area: `src/actions/posts.cr` |
| One endpoint | A decorated function | `post "/posts", :create_post do` in that file |
| Its input | A Pydantic model | `src/contracts/posts/create_post_contract.cr` |
| Its JSON | A Pydantic `response_model` | `src/views/posts/create_post.jbuilder` |
| Wiring | `app.include_router(router)` | `require "./actions/**"` and `"./contracts/**"` in `src/app.cr` |

See [Project Structure](/guide/project-structure).

## Action

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Handle a request | `@router.post("/posts")` on a function | `post "/posts", :create_post do ... end` in `Posts` |
| Read typed input | `req: CreatePost` parameter | `input = validate(CreatePostContract)` |
| Read a header | `x_key: Annotated[str \| None, Header()] = None` | `request.headers["X-Key"]?` |
| Raw body | `await request.body()` | `raw_body` |
| Get a service | `Depends(get_session)` | `store` and other methods on the base action |
| Request ID | Add your own middleware | `request.request_id`, also sent as `X-Request-Id` |
| Full URL | `request.url` | `request.url`, with the scheme and host from trusted proxies |

```python
# FastAPI
@router.post("/posts", status_code=201, response_model=PostOut)
def create_post(req: CreatePost, session: SessionDep):
    post = Post(title=req.title, body=req.body)
    session.add(post)
    session.commit()
    return post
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

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Declare | `@app.get("/posts/{post_id}")` | `get "/posts/:id", :show_post do` |
| Other methods | `@app.post`, `put`, `patch`, `delete`, `options`, `head` | `post`, `put`, `patch`, `delete`, `options`, `head` |
| Prefix | `APIRouter(prefix="/posts")` | Write the full path on each action |
| Path variable | `post_id: int` parameter | `required :id, Int64` in the contract |
| Query parameter | `page: int = 1` parameter | `optional :page, Int32` in the contract |
| WebSocket | `@app.websocket("/chat/{room}")` | `ws "/chat/:room"` |
| Health check | Add your own route | `GET /healthcheck`, built in |

See [Routing](/guide/routing).

## Contract

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Declare input | A Pydantic `BaseModel` | `schema do ... end` in a `RequestValidation::Contract` |
| Required, not blank | `title: str = Field(min_length=1)` | `required :title, String, filled: true` |
| Length | `Field(max_length=200)` | `max_size: 200` |
| Number range | `Field(ge=1, le=100)` | `gteq: 1, lteq: 100` |
| Fixed values | `Literal["newest", "oldest"]` | `allowed_values: ["newest", "oldest"]` |
| Optional | `title: str \| None = None` | `optional :title, String` → `String?` |
| Nested object | A field typed as another model | `required :shipping, AddressContract` |
| Cross-field check | `@model_validator(mode="after")` | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Ignored by default; `extra="forbid"` rejects them | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | `"bio" in model.model_fields_set` | `input.bio_present?` |
| On failure | `422` with a `detail` list: `loc`, `msg`, `type` | `422` with every error: `source`, `path`, `code`, `params` |
| Custom error body | `@app.exception_handler(RequestValidationError)` | Override `render_validation_errors` in the base action |

See [Request Contracts](/guide/contracts).

## Responses

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| JSON | Return a model or a dict | `render` (template) or `render_json(value)` |
| Status | `status_code=201` on the decorator | `status_code: 201` |
| Text | `PlainTextResponse("pong")` | `render_plain "pong"` |
| File | `FileResponse(path, filename=...)` | `render_file path, content_type:, filename:` |
| Redirect | `RedirectResponse("/posts")` | `redirect "/posts"` |
| No body | `Response(status_code=204)` | `render_empty status_code: 204` |
| Header | A `response: Response` parameter, then `response.headers[...]` | `response.headers[...]`, before rendering |

See [Responses](/guide/responses).

## Filters

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Run before handlers | A dependency in `dependencies=[Depends(auth)]` | `before: authenticate` on an action |
| Run after | A `yield` dependency, or `BackgroundTasks` | `after: record_view` on an action |
| Stop the request | `raise HTTPException(401)` | Render, then `return byebye` |
| Protect a group | `APIRouter(dependencies=[Depends(auth)])` | `before authenticate` at the top of the class |
| Exempt one endpoint | Put it on another router | `skip: authenticate` on the action |

See [Filters](/guide/filters).

## SQL queries

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Data access | SQLAlchemy or SQLModel, with your own models | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | `session.get(Post, id)` → model or `None` | `store.get_post?(id:)` → row or `nil` |
| Must exist | Check for `None`, raise `HTTPException(404)` | `store.get_post(id:)` raises if missing |
| Custom query | `select(Post).where(...)`, or `text("...")` | `-- name: ListPosts :many`, checked by `bin/cobo generate` |
| Rows changed | `result.rowcount` | `:execrows` → `Int64` |
| Transaction | `with session.begin():` | `store.transaction do \|tx\| ... end` |
| N+1 | `selectinload(Post.comments)` | One query with `ANY(...)`, then `group_by` |
| SQL log | `create_engine(..., echo=True)` | `Runcobo::QueryLog.observer` |

See [Database Access](/guide/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

## Migrations

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Tool | Alembic | dbmate, through `bin/cobo db` |
| File | `alembic/versions/<rev>_create_comments.py` | `db/migrations/20261204093547_create_comments.sql` |
| New migration | `alembic revision -m "create comments"` | `bin/cobo db new create_comments` |
| Rollback | `downgrade()` in the same file; `alembic downgrade -1` | `-- migrate:down` in the same file; `bin/cobo db rollback` |
| Status | `alembic current` | `bin/cobo db status` |
| Check rollbacks | — | `bin/cobo db verify` |

See [Migrations](/cli/database).

## Templates

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| JSON shape | A Pydantic `response_model` | A `.jbuilder` file named after the action |
| Reuse a shape | A shared Pydantic model | `json.partial! "posts/partials/post", post: post` |
| HTML | Jinja2 through `Jinja2Templates` | ECR (`.ecr`) or Water (`.water`), compiled in |
| HTML partial | Jinja2 `{% include %}` | `<%= partial "posts/partials/post" %>`, sees the template's variables |
| Escape HTML | Jinja2 escapes values in HTML templates | Water escapes text; in ECR write `<%= h(post.title) %>` |
| Layout | Jinja2 `{% extends %}` | `layout "application"` and `yield_content` |
| Missing template | Error at request time | Compile error |

See [Views](/guide/views).

## I18n

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Declare locales | Not built in; Babel or gettext | `Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])` |
| Files | `locales/<locale>/LC_MESSAGES/messages.po` | `config/locales/app.<locale>.yml` |
| Translate | `_("Posts")` | `I18n.t("posts.title")` |
| Arguments | `%(author)s` or `{author}`, filled at runtime | `%{author}` named, checked at compile time |
| Plurals | `ngettext(...)` | `zero`/`one`/`other` keys + `count:` |
| Pick the locale | Read `Accept-Language` in a dependency | `I18n.locale = request.preferred_locale(...)` in a `before` filter |
| Missing key | Returns the source text | Compile error |

See [Translations (I18n)](/guide/i18n).

## Background jobs

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Run later, in memory | `BackgroundTasks`, after the response | — |
| Durable queue | Celery, RQ or arq, with Redis or a broker | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Define a job | A Celery `@app.task` function | `class X < Slate::Job` with `def perform(post_id : Int64)` |
| Enqueue in a transaction | Outbox pattern, by hand | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Delay | `task.apply_async(countdown=600)` | `Job.set(wait: 10.minutes).enqueue(...)` |
| Retries | `autoretry_for`, `max_retries` | `retry 5`, `retry_on`, `discard_on` |
| Recurring | Celery beat | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Run workers | `celery -A app worker` | `bin/cobo runner src/worker.cr`, or inside the web process |
| Dashboard | Flower, for Celery | `/jobs`, mounted by `bin/cobo add queue` |

See [Background Jobs](/guide/jobs).

## Pagination

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Read page input | `skip: int = 0, limit: int = 100` parameters | `optional :page, Int32` + `optional :per_page, Int32` |
| Query | `.offset(skip).limit(limit)` | `store.list_posts(row_limit:, row_offset:)` |
| Offset math | By hand, or the fastapi-pagination package | `Runcobo::Pagination.new(input.page, input.per_page)` |
| Cursor pages | By hand, or fastapi-pagination's `CursorPage` | `Runcobo::CursorPagination.new(input.cursor, input.per_page)`, then `cursor.get?(:id, Int64)` and `cursor.next(rows) { \|row\| {id: row.id} }` |
| Total | A `count()` query | A `COUNT(*)` query |

See [Pagination](/guide/pagination).

## OpenAPI

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Library | Built in | Built in: `bin/cobo add openapi` |
| Generate | At runtime, `/openapi.json` | `bin/cobo openapi`, no app or database needed |
| Describe a field | `Field(description="...", examples=[...])` | `field :title, desc: "...", eg: "..."` in an `openapi` block |
| Describe an endpoint | `summary="..."` on the decorator | `summary "..."` in the action's `openapi` block |
| Swagger UI | `/docs` | `/docs`, while OpenAPI is on |

See [OpenAPI Documents](/guide/openapi).

## Cookies and signed tokens

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Session | Starlette `SessionMiddleware`, a signed cookie | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Set a cookie | `response.set_cookie(...)` | `cookies.set :name, value` |
| Read a cookie | A `Cookie()` parameter, or `request.cookies` | `cookies.get?(:name)`, or `cookies.encrypted.get?(:name)` |
| Signed token | itsdangerous, or JWT | `Runcobo::MessageVerifier#generate` / `verify?` |
| Encrypted token | Your own, for example Fernet | `Runcobo::MessageEncryptor` |

See [Cookies & Sessions](/guide/cookies).

## Security

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Authentication | A security dependency such as `OAuth2PasswordBearer` | A `before` filter on a base action |
| CORS | `app.add_middleware(CORSMiddleware, allow_origins=[...])` | `Runcobo::CORSHandler.new(origins: [...])` |
| CSRF | Not built in | Automatic when an action uses `session` on a non-GET request; otherwise check `Origin` in a `before` filter |
| Security headers | Your own middleware | Set them in a `before` filter |
| Behind a proxy | Uvicorn `--proxy-headers --forwarded-allow-ips` | `Runcobo::ProxyConfig.new(trusted_proxies: [...])` |
| Rate limiting | Not built in; the slowapi package | `rate_limit: {to: 10, within: 1.minute}` on an action |

See [Security](/guide/security).

## Server

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Server | Uvicorn, an ASGI server | Crystal's `HTTP::Server`, `Runcobo.start` |
| Port | `fastapi run --port 8080` | `PORT=8080`, or `Runcobo.start(port: 8080)` |
| Middleware | `@app.middleware("http")` or `app.add_middleware` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | `Depends(...)` | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Map an exception to a status | `@app.exception_handler(NotFoundError)` | `rescue_from` in a base action |
| Unhandled error | `@app.exception_handler(Exception)` | `Runcobo::ErrorHandler`, optionally with a block |
| Failing service | Not built in; a package such as pybreaker | `Runcobo::CircuitBreaker.new("payments").call { ... }` |
| Static files | `app.mount("/static", StaticFiles(directory="static"))` | `Runcobo::StaticFiles.new("/assets", directory: "public")` |
| Log level | `--log-level` on the server, or `logging` | `Log.setup_from_env` + `LOG_LEVEL` |

See [Server & Middleware](/guide/server).

## Real-time and uploads

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Server-sent events | `response_class=EventSourceResponse` and `yield` | `stream do \|events\| ... end` |
| WebSocket | `@app.websocket` + `await websocket.accept()` | `websocket do \|socket\| ... end` on a `ws` route |
| Upload | `file: UploadFile` (needs `python-multipart`) | `upload("file")` |
| Size limit | Not built in; set it on the proxy | Override `max_request_body_size` on the action |

See [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

## Configuration and deployment

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Settings | pydantic-settings `BaseSettings` | Environment variables; `runcobo.yml` for `cobo` |
| Secrets | Environment variables or `.env` | Environment variables |
| Build | No build; ship the source and a virtualenv | `crystal build src/main.cr --release` → one native binary |
| Container | A Python base image with dependencies | A small image with one binary |
| Deploy scripts | Your own | `bin/cobo add deploy`, or `--docker` |
| Migrate in production | `alembic upgrade head` | `bin/cobo db migrate production` |
| Console or task in production | `python script.py` with production settings | `bin/cobo console production`, `bin/cobo task run NAME production` |

See [Deployment](/guide/deployment).

## Testing

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Request test | `TestClient(app).post("/posts", json=...)` | `dispatch("POST", "/posts", body, json_headers)` |
| Full app | `TestClient(app)` | `dispatch` through `Blog::RouteHandler`, with `TEST_STORE` |
| Test database | Your own fixture, `app.dependency_overrides` | `bin/cobo test --prepare` |
| Jobs | Celery's eager mode, or your own | `Slate::Testing.capture` |

See [Testing](/guide/testing).
