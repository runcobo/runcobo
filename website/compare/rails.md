---
description: Ruby on Rails → Runcobo, section by section. Find the Rails way you know and read the Runcobo way next to it.
outline: [2, 2]
---

# Ruby on Rails → Runcobo Cheat Sheet

Every row is one job, the Rails way and the Runcobo way. Sections follow the [Runcobo Cheat Sheet](/guide/cheatsheet), so the two pages line up. Compared: Rails 8.1, Runcobo 3.6. For a longer walk-through, see [Coming from Rails](/migrate/rails).

## New project

| Task | Rails | Runcobo |
| --- | --- | --- |
| Create | `rails new blog` | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | `bundle install` | `shards install` (also builds `bin/cobo`) |
| Pick a database | `rails new blog --database=postgresql` (SQLite by default) | `bin/cobo init` (PostgreSQL), or `--database mysql`, `sqlite`, `none` |
| Run in development | `bin/dev` | `bin/cobo dev` |

See [Installation](/guide/installation).

## Commands

| Task | Rails | Runcobo |
| --- | --- | --- |
| Run and restart on change | `bin/dev` (code reloads in place) | `bin/cobo dev` |
| List routes | `bin/rails routes` | `bin/cobo routes` |
| Run tests | `bin/rails test` | `bin/cobo test` |
| Migrate | `bin/rails db:migrate` | `bin/cobo db migrate` |
| Generate data-access code | — (Active Record reads the schema at runtime) | `bin/cobo generate` |
| Open a console | `bin/rails console` | `bin/cobo console` |
| Run a script with the app | `bin/rails runner FILE` | `bin/cobo runner FILE` |
| Run a project task | `bin/rails NAME`, a Rake task | `bin/cobo task run NAME`, from `runcobo.yml` |

See the [CLI reference](/cli/).

## An endpoint's files

| Task | Rails | Runcobo |
| --- | --- | --- |
| Group code | `app/controllers`, `app/models`, `app/views` | By business area: `src/actions/posts.cr` |
| One endpoint | An action method on a controller | `post "/posts", :create_post do` in that file |
| Its input | Strong parameters + model validations | `src/contracts/posts/create_post_contract.cr` |
| Its JSON | `app/views/posts/create.json.jbuilder` | `src/views/posts/create_post.jbuilder` |
| Wiring | `config/routes.rb` + autoloading | `require "./actions/**"` and `"./contracts/**"` in `src/app.cr` |

See [Project Structure](/guide/project-structure).

## Action

| Task | Rails | Runcobo |
| --- | --- | --- |
| Handle a request | `def create` in `PostsController` | `post "/posts", :create_post do ... end` in `Posts` |
| Read typed input | `params.expect(post: [:title, :body])`, all strings | `input = validate(CreatePostContract)`, typed |
| Read a header | `request.headers["X-Key"]` | `request.headers["X-Key"]?` |
| Raw body | `request.raw_post` | `raw_body` |
| Get a service | Models and globals | `store` and other methods on the base action |
| Request ID | `request.request_id`, also sent as `X-Request-Id` | `request.request_id`, also sent as `X-Request-Id` |
| Full URL | `request.url` | `request.url`, with the scheme and host from trusted proxies |

```ruby
# Rails
def create
  @post = Post.new(params.expect(post: [:title, :body]))
  if @post.save
    render :show, status: :created
  else
    render json: @post.errors, status: 422
  end
end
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

| Task | Rails | Runcobo |
| --- | --- | --- |
| Declare | `get "/posts/:id", to: "posts#show"` or `resources :posts` | `get "/posts/:id", :show_post do` |
| Other methods | `post`, `put`, `patch`, `delete`, `match` | `post`, `put`, `patch`, `delete`, `options`, `head` |
| Prefix | `namespace :admin` or `scope` | Write the full path on each action |
| Path variable | `params[:id]`, a string | `required :id, Int64` in the contract |
| Query parameter | `params[:page]`, a string | `optional :page, Int32` in the contract |
| WebSocket | Action Cable channels | `ws "/chat/:room"` |
| Health check | `GET /up`, generated | `GET /healthcheck`, built in |

See [Routing](/guide/routing).

## Contract

| Task | Rails | Runcobo |
| --- | --- | --- |
| Declare input | `params.expect` for shape, `validates` on the model for rules | `schema do ... end` in a `RequestValidation::Contract` |
| Required, not blank | `validates :title, presence: true` | `required :title, String, filled: true` |
| Length | `length: { maximum: 200 }` | `max_size: 200` |
| Number range | `numericality: { in: 1..100 }` | `gteq: 1, lteq: 100` |
| Fixed values | `inclusion: { in: %w[newest oldest] }` | `allowed_values: ["newest", "oldest"]` |
| Optional | Leave it out of `validates` | `optional :title, String` → `String?` |
| Nested object | `accepts_nested_attributes_for` | `required :shipping, AddressContract` |
| Cross-field check | `validates :password, confirmation: true`, or `validate :method` | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Dropped by strong parameters; `action_on_unpermitted_parameters = :raise` rejects | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | `params[:post].key?(:bio)` | `input.bio_present?` |
| On failure | What you render, usually `422` with `model.errors` | `422` with every error: `source`, `path`, `code`, `params` |
| Custom error body | Render your own in the controller | Override `render_validation_errors` in the base action |

See [Request Contracts](/guide/contracts).

## Responses

| Task | Rails | Runcobo |
| --- | --- | --- |
| JSON | `render json: post`, or a Jbuilder view | `render` (template) or `render_json(value)` |
| Status | `status: :created` | `status_code: 201` |
| Text | `render plain: "pong"` | `render_plain "pong"` |
| File | `send_file path, filename: ...` | `render_file path, content_type:, filename:` |
| Redirect | `redirect_to posts_path` | `redirect "/posts"` |
| No body | `head :no_content` | `render_empty status_code: 204` |
| Header | `response.headers[...]` | `response.headers[...]`, before rendering |

See [Responses](/guide/responses).

## Filters

| Task | Rails | Runcobo |
| --- | --- | --- |
| Run before handlers | `before_action :authenticate` | `before: authenticate` on an action |
| Run after | `after_action :record_view` | `after: record_view` on an action |
| Stop the request | Render or redirect inside the callback | Render, then `return byebye` |
| Protect a group | Declare it in a parent controller | `before authenticate` at the top of the class |
| Exempt one endpoint | `skip_before_action :authenticate` | `skip: authenticate` on the action |

See [Filters](/guide/filters).

## SQL queries

| Task | Rails | Runcobo |
| --- | --- | --- |
| Data access | Active Record models | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | `Post.find_by(id: id)` → model or `nil` | `store.get_post?(id:)` → row or `nil` |
| Must exist | `Post.find(id)` raises `RecordNotFound` | `store.get_post(id:)` raises if missing |
| Custom query | Scopes, or `find_by_sql` | `-- name: ListPosts :many`, checked by `bin/cobo generate` |
| Rows changed | `update_all` returns the count | `:execrows` → `Int64` |
| Transaction | `Post.transaction do ... end` | `store.transaction do \|tx\| ... end` |
| N+1 | `includes(:comments)`, `strict_loading` | One query with `ANY(...)`, then `group_by` |
| SQL log | The development log | `Runcobo::QueryLog.observer` |

See [Database Access](/guide/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

## Migrations

| Task | Rails | Runcobo |
| --- | --- | --- |
| Tool | Active Record migrations, in Ruby | dbmate, through `bin/cobo db` |
| File | `db/migrate/20261204093547_create_comments.rb` | `db/migrations/20261204093547_create_comments.sql` |
| New migration | `bin/rails generate migration CreateComments` | `bin/cobo db new create_comments` |
| Rollback | `change` or `down`; `bin/rails db:rollback` | `-- migrate:down` in the same file; `bin/cobo db rollback` |
| Status | `bin/rails db:migrate:status` | `bin/cobo db status` |
| Check rollbacks | — | `bin/cobo db verify` |

See [Migrations](/cli/database).

## Templates

| Task | Rails | Runcobo |
| --- | --- | --- |
| JSON shape | Jbuilder view in `app/views` | A `.jbuilder` file named after the action |
| Reuse a shape | `json.partial! "posts/post", post: post` | `json.partial! "posts/partials/post", post: post` |
| HTML | ERB | ECR (`.ecr`) or Water (`.water`), compiled in |
| HTML partial | `<%= render "posts/post", post: post %>` | `<%= partial "posts/partials/post" %>`, sees the template's variables |
| Escape HTML | ERB escapes `<%= %>` | Water escapes text; in ECR write `<%= h(post.title) %>` |
| Layout | `app/views/layouts/application.html.erb` + `yield` | `layout "application"` and `yield_content` |
| Missing template | Error at request time | Compile error |

See [Views](/guide/views).

## I18n

| Task | Rails | Runcobo |
| --- | --- | --- |
| Declare locales | `config.i18n.available_locales = [:en, :"zh-CN"]` | `Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])` |
| Files | `config/locales/*.yml` | `config/locales/app.<locale>.yml` |
| Translate | `t("posts.title")` | `I18n.t("posts.title")` |
| Arguments | `%{author}` named, filled at runtime | `%{author}` named, checked at compile time |
| Plurals | `one`/`other` keys + `count:` | `zero`/`one`/`other` keys + `count:` |
| Pick the locale | `I18n.with_locale` in an `around_action` | `I18n.locale = request.preferred_locale(...)` in a `before` filter |
| Missing key | "Translation missing" text, or `raise_on_missing_translations` | Compile error |

See [Translations (I18n)](/guide/i18n).

## Background jobs

| Task | Rails | Runcobo |
| --- | --- | --- |
| Run later, in memory | `:async` adapter | — |
| Durable queue | Solid Queue, the default, in a database | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Define a job | `class X < ApplicationJob` with `def perform(post)` | `class X < Slate::Job` with `def perform(post_id : Int64)` |
| Enqueue in a transaction | `enqueue_after_transaction_commit`, after the commit | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Delay | `X.set(wait: 10.minutes).perform_later(...)` | `Job.set(wait: 10.minutes).enqueue(...)` |
| Retries | `retry_on`, `discard_on` | `retry 5`, `retry_on`, `discard_on` |
| Recurring | `config/recurring.yml` | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Run workers | `bin/jobs`, or inside Puma | `bin/cobo runner src/worker.cr`, or inside the web process |
| Dashboard | Mission Control – Jobs | `/jobs`, mounted by `bin/cobo add queue` |

See [Background Jobs](/guide/jobs).

## Pagination

| Task | Rails | Runcobo |
| --- | --- | --- |
| Read page input | `params[:page]` | `optional :page, Int32` + `optional :per_page, Int32` |
| Query | `Post.limit(n).offset(m)`, or the pagy gem | `store.list_posts(row_limit:, row_offset:)` |
| Offset math | By hand, or a gem | `Runcobo::Pagination.new(input.page, input.per_page)` |
| Cursor pages | pagy's keyset paginator, or by hand | `Runcobo::CursorPagination.new(input.cursor, input.per_page)`, then `cursor.get?(:id, Int64)` and `cursor.next(rows) { \|row\| {id: row.id} }` |
| Total | `Post.count` | A `COUNT(*)` query |

See [Pagination](/guide/pagination).

## OpenAPI

| Task | Rails | Runcobo |
| --- | --- | --- |
| Library | A gem such as rswag | Built in: `bin/cobo add openapi` |
| Generate | From request specs | `bin/cobo openapi`, no app or database needed |
| Describe a field | In the spec's schema hash | `field :title, desc: "...", eg: "..."` in an `openapi` block |
| Describe an endpoint | In the spec | `summary "..."` in the action's `openapi` block |
| Swagger UI | A mounted engine | `/docs`, while OpenAPI is on |

See [OpenAPI Documents](/guide/openapi).

## Cookies and signed tokens

| Task | Rails | Runcobo |
| --- | --- | --- |
| Session | `session[:user_id] = id`, an encrypted cookie | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Set a cookie | `cookies.encrypted[:name] = value` | `cookies.encrypted.set :name, value` |
| Read a cookie | `cookies[:name]`, `cookies.encrypted[:name]` | `cookies.get?(:name)`, or `cookies.encrypted.get?(:name)` |
| Signed token | `ActiveSupport::MessageVerifier` | `Runcobo::MessageVerifier#generate` / `verify?` |
| Encrypted token | `ActiveSupport::MessageEncryptor` | `Runcobo::MessageEncryptor` |

See [Cookies & Sessions](/guide/cookies).

## Security

| Task | Rails | Runcobo |
| --- | --- | --- |
| Authentication | `bin/rails generate authentication`, or Devise | A `before` filter on a base action |
| CORS | The rack-cors gem | `Runcobo::CORSHandler.new(origins: [...])` |
| CSRF | On by default for HTML forms | Automatic when an action uses `session` on a non-GET request; otherwise check `Origin` in a `before` filter |
| Security headers | Set by default | Set them in a `before` filter |
| Behind a proxy | `config.action_dispatch.trusted_proxies` | `Runcobo::ProxyConfig.new(trusted_proxies: [...])` |
| Rate limiting | `rate_limit to: 10, within: 3.minutes` in a controller | `rate_limit: {to: 10, within: 1.minute}` on an action |

See [Security](/guide/security).

## Server

| Task | Rails | Runcobo |
| --- | --- | --- |
| Server | Puma | Crystal's `HTTP::Server`, `Runcobo.start` |
| Port | `PORT=8080` | `PORT=8080`, or `Runcobo.start(port: 8080)` |
| Middleware | Rack middleware, `config.middleware.use` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | Globals, `Current` attributes | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Map an exception to a status | `rescue_from` in a controller | `rescue_from` in a base action |
| Unhandled error | `public/500.html` | `Runcobo::ErrorHandler`, optionally with a block |
| Failing service | A gem such as circuitbox or stoplight | `Runcobo::CircuitBreaker.new("payments").call { ... }` |
| Static files | `public/` | `Runcobo::StaticFiles.new("/assets", directory: "public")` |
| Log level | `config.log_level` | `Log.setup_from_env` + `LOG_LEVEL` |

See [Server & Middleware](/guide/server).

## Real-time and uploads

| Task | Rails | Runcobo |
| --- | --- | --- |
| Server-sent events | `ActionController::Live` | `stream do \|events\| ... end` |
| WebSocket | Action Cable | `websocket do \|socket\| ... end` on a `ws` route |
| Upload | Active Storage, or `params[:file]` | `upload("file")` |
| Size limit | On the proxy, or your own check | Override `max_request_body_size` on the action |

See [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

## Configuration and deployment

| Task | Rails | Runcobo |
| --- | --- | --- |
| Settings | `config/environments/*.rb` | Environment variables; `runcobo.yml` for `cobo` |
| Secrets | `bin/rails credentials:edit` | Environment variables |
| Build | No build; ship the source and gems | `crystal build src/main.cr --release` → one native binary |
| Container | The generated `Dockerfile` | A small image with one binary |
| Deploy scripts | Kamal, generated | `bin/cobo add deploy`, or `--docker` |
| Migrate in production | `bin/rails db:prepare` on boot | `bin/cobo db migrate production` |
| Console or task in production | `bin/rails console -e production` on a server | `bin/cobo console production`, `bin/cobo task run NAME production` |

See [Deployment](/guide/deployment).

## Testing

| Task | Rails | Runcobo |
| --- | --- | --- |
| Request test | `post posts_url, params: ..., as: :json` | `dispatch("POST", "/posts", body, json_headers)` |
| Full app | `ActionDispatch::IntegrationTest` | `dispatch` through `Blog::RouteHandler`, with `TEST_STORE` |
| Test database | `bin/rails db:test:prepare` + fixtures | `bin/cobo test --prepare` |
| Jobs | `assert_enqueued_with` | `Slate::Testing.capture` |

See [Testing](/guide/testing).
