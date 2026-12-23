---
description: Know FastAPI? The same endpoint in both frameworks, what works differently in Runcobo, and a table of common jobs side by side.
---

# Runcobo for FastAPI Developers

Creating a post in both:

```python [FastAPI]
@router.post("/posts", status_code=201, response_model=PostOut)
def create_post(req: CreatePost, session: SessionDep):
    post = Post(title=req.title, body=req.body)
    session.add(post)
    session.commit()
    return post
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

- **A Pydantic model becomes a contract,** which covers the path, the query and the body together.
- **Types are checked before the app runs.** A wrong attribute or a possible `nil` stops the build.
- **There are no ORM models.** You write named SQL queries, and each becomes a typed method on `store`.
- **OpenAPI is opt-in.** `bin/cobo add openapi` turns it on; requests are documented from your contracts, and you declare the response fields.
- **You ship one native binary,** with no interpreter or virtualenv on the server.

## Side by side

The jobs you already know in FastAPI, and how you do them here. For more of the Runcobo side, see the [Cheat Sheet](/guide/cheatsheet). Compared: FastAPI 0.16x with Pydantic 2, SQLAlchemy 2 and Alembic, Runcobo 3.7.

### Get going

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Create a project | A folder with `main.py` | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | `pip install "fastapi[standard]"` in a virtualenv | `shards install` (also builds `bin/cobo`) |
| Run in development | `fastapi dev main.py` | `bin/cobo dev` |
| List routes | Read `/docs`, or loop over `app.routes` | `bin/cobo routes` |
| Run tests | `pytest` | `bin/cobo test` |
| Open a console | `python`, then import your modules | `bin/cobo console`, app loaded |

More: [Installation](/guide/installation) and [the `cobo` commands](/cli/).

### Take a request

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Declare a route | `@app.get("/posts/{post_id}")` | `get "/posts/:id", :show_post do` |
| Read a path variable | `post_id: int` parameter | `required :id, Int64` in the contract |
| Read a query parameter | `page: int = 1` parameter | `optional :page, Int32` in the contract |
| Read a JSON body | `req: CreatePost` parameter | `input = validate(CreatePostContract)` |
| Required, not blank | `title: str = Field(min_length=1)` | `required :title, String, filled: true` |
| Length | `Field(max_length=200)` | `max_size: 200` |
| Cross-field check | `@model_validator(mode="after")` | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Ignored by default; `extra="forbid"` rejects them | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | `"bio" in model.model_fields_set` | `input.bio_present?` |
| When input is invalid | `422` with a `detail` list: `loc`, `msg`, `type` | `422` with every error: `source`, `path`, `code`, `params` |

More: [Routing](/guide/routing) and [Contracts](/guide/contracts).

### Send a response

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Send JSON | Return a model or a dict | `render` (template) or `render_json(value)` |
| Set the status | `status_code=201` on the decorator | `status_code: 201` |
| Send no body | `Response(status_code=204)` | `render_empty status_code: 204` |
| Send a file | `FileResponse(path, filename=...)` | `render_file path, content_type:, filename:` |
| Shape the JSON | A Pydantic `response_model` | A `.jbuilder` file named after the action |
| Render HTML | Jinja2 through `Jinja2Templates` | ECR (`.ecr`) or Water (`.water`), compiled in |

More: [Responses](/guide/responses) and [Views](/guide/views).

### Around the endpoint

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Run code before an endpoint | A dependency in `dependencies=[Depends(auth)]` | `before: authenticate` on an action |
| Stop the request | `raise HTTPException(401)` | Render, then `return byebye` |
| Protect a group of endpoints | `APIRouter(dependencies=[Depends(auth)])` | `before authenticate` at the top of the class |
| Map an exception to a status | `@app.exception_handler(NotFoundError)` | `rescue_from` in a base action |
| Middleware | `@app.middleware("http")` or `app.add_middleware` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | `Depends(...)` | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Rate limiting | Not built in; the slowapi package | `rate_limit: {to: 10, within: 1.minute}` on an action |
| CORS | `app.add_middleware(CORSMiddleware, allow_origins=[...])` | `Runcobo::CORSHandler.new(origins: [...])` |

More: [Filters](/guide/filters), [Error Handling](/guide/errors), [Server & Middleware](/guide/server) and [Security](/guide/security).

### Work with data

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Data access | SQLAlchemy or SQLModel, with your own models | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | `session.get(Post, id)` → model or `None` | `store.get_post?(id:)` → row or `nil` |
| Use a transaction | `with session.begin():` | `store.transaction do \|tx\| ... end` |
| Avoid N+1 queries | `selectinload(Post.comments)` | One query with `ANY(...)`, then `group_by` |
| Create a migration | `alembic revision -m "create comments"` | `bin/cobo db new create_comments` |
| Run migrations | `alembic upgrade head` | `bin/cobo db migrate` |
| Turn a page number into an offset | By hand, or the fastapi-pagination package | `Runcobo::Pagination.new(input.page, input.per_page)` |

More: [Database Access](/guide/database), [Migrations](/cli/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

### Go further

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Store a session | Starlette `SessionMiddleware`, a signed cookie | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Queue a job | Celery, RQ or arq, with Redis or a broker | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Enqueue in a transaction | Outbox pattern, by hand | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Recurring jobs | Celery beat | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Translate | `_("Posts")` | `I18n.t("posts.title")` |
| OpenAPI document | Built in | Built in: `bin/cobo add openapi` |
| Swagger UI | `/docs` | `/docs`, while OpenAPI is on |
| Server-sent events | `response_class=EventSourceResponse` and `yield` | `stream do \|events\| ... end` |
| WebSocket | `@app.websocket("/chat/{room}")` | `ws "/chat/:room"` |
| Take an upload | `file: UploadFile` (needs `python-multipart`) | `upload("file")` |

More: [Cookies & Sessions](/guide/cookies), [Background Jobs](/guide/jobs), [Translations](/guide/i18n), [OpenAPI](/guide/openapi), [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

### Test and ship

| Task | FastAPI | Runcobo |
| --- | --- | --- |
| Request test | `TestClient(app).post("/posts", json=...)` | `dispatch("POST", "/posts", body, json_headers)` |
| Build for production | No build; ship the source and a virtualenv | `crystal build src/main.cr --release` → one native binary |
| Container image | A Python base image with dependencies | A small image with one binary |
| Deploy scripts | Your own | `bin/cobo add deploy`, or `--docker` |

More: [Testing](/guide/testing) and [Deployment](/guide/deployment).
