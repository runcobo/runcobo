---
description: Every part of Rails and its common gems, with what replaces it in Runcobo. A lookup table and an order of work for migrating an app by hand or with an AI assistant.
---

# Rails → Runcobo Map

Look up a part of Rails and see what replaces it. The tables follow Rails' own components, then common gems. Compared: Rails 8.1, Runcobo 3.7.

New to Runcobo? Read [Coming from Rails](/migrate/rails) first: it explains the same ideas with code. Moving a whole app? There's an [order of work](#migrating-with-an-ai-assistant) at the end, which also suits an AI assistant.

The **Kind** column says where the replacement comes from:

| Kind | Meaning |
| --- | --- |
| **Built in** | Part of Runcobo or the `cobo` CLI |
| **Stdlib** | Crystal itself: its standard library or its tools (`crystal spec`, `crystal tool format`) |
| **Shard** | A Crystal library you add to `shard.yml` |
| **Yours** | Not provided: a few lines in your app, or your infrastructure |
| **—** | Nothing to add: not needed in Runcobo, or no replacement |

When a row names several replacements, Kind is about the first.

## Project and tooling (Railties)

| Rails | Runcobo | Kind |
| --- | --- | --- |
| `rails new` | `crystal init app NAME` + `bin/cobo init` | Built in |
| `rails new --database=postgresql` | `bin/cobo init`, for PostgreSQL; or `--database mysql`, `sqlite`, `none` | Built in |
| `app/` + Zeitwerk autoloading | `src/`; `src/app.cr` requires everything with `require "./actions/**"` and `require "./contracts/**"` | Built in |
| `config/application.rb`, initializers | `src/app.cr` (load) and `src/main.cr` (start), plain Crystal | Built in |
| `config/environments/*.rb` | Environment variables; `cobo dev`/`cobo test` set them from [`runcobo.yml`](/cli/configuration) | Built in |
| Credentials, `secret_key_base` | Environment variables; `secret_environment` generates one for development | Built in |
| `rails server`, code reloading | `bin/cobo dev`: rebuilds and restarts on save | Built in |
| `rails console`, `rails runner` | `bin/cobo console`, `bin/cobo runner FILE`; add `staging` or `production` to use that database | Built in |
| `rails dbconsole` | `bin/cobo db console`, or `bin/cobo db console production` | Built in |
| Rake tasks | Project tasks in `runcobo.yml`, run with `bin/cobo task run NAME [production]` | Built in |
| `rails routes` | `bin/cobo routes` | Built in |
| `config.log_level` | `LOG_LEVEL`, read by `Log.setup_from_env` | Stdlib |
| `rails generate` | No code generators; `cobo init`, `cobo add deploy`, `cobo add openapi` and `cobo add queue` set up a project, and `cobo db new NAME` writes a migration | — |
| Bootsnap | Not needed: the app is compiled | — |
| `GET /up` health check | `GET /healthcheck` | Built in |
| Puma, workers | Built-in server; one process per core with `REUSE_PORT=true` | Built in |

## Routing and middleware (Action Dispatch)

| Rails | Runcobo | Kind |
| --- | --- | --- |
| `config/routes.rb` | Each [action](/guide/actions) declares its own routes: `get "/posts/:id"` | Built in |
| `resources :posts` | One action per endpoint in `src/actions/posts.cr`: `get "/posts", :list_posts do`, `get "/posts/:id", :show_post do`, … | Built in |
| `namespace :admin`, `scope` | A module (`Admin::Posts::…`) and the full path in each route | Built in |
| Route constraints | Path parameter types and formats in the [contract](/guide/contracts) | Built in |
| `posts_path`, `url_for` | None; write paths as strings | Yours |
| Rack middleware | [Handlers](/guide/server#handlers) (`HTTP::Handler`) | Built in |
| `request.request_id`, `request.remote_ip`, `request.url` | Request IDs in logs; `request.remote_ip`, `request.url` with [trusted proxies](/guide/proxies) | Built in |
| `force_ssl` | TLS at the proxy, or the server's [TLS options](/guide/server#options) | Built in |
| `rack-cors` | [`Runcobo::CORSHandler`](/guide/security#cors) | Built in |
| `config.action_dispatch.trusted_proxies` | [`Runcobo::ProxyConfig`](/guide/proxies) | Built in |
| `rack-attack`, `rate_limit` | `rate_limit: {to:, within:, by:}` on an action ([rate limiting](/guide/security#rate-limiting)), or limits at the proxy | Built in |
| `public/` files | [`Runcobo::StaticFiles`](/guide/static-files) | Built in |

## Controllers (Action Controller)

| Rails | Runcobo | Kind |
| --- | --- | --- |
| A controller and its methods | One [class per area](/guide/actions), with a named action per endpoint | Built in |
| `ApplicationController` | `Blog::BaseAction` | Built in |
| `params`, `params.require(...).permit(...)` | `input = validate(SomeContract)`: typed fields, or a `422` | Built in |
| `before_action` / `after_action` / `skip_before_action` | [`before` / `after` / `skip`](/guide/filters) | Built in |
| `only:` / `except:` on filters | `before: authenticate` on the actions that need it, or `skip: authenticate` on those that don't | Built in |
| `around_action` | A `before` and an `after` filter, or a handler | Built in |
| `rescue_from` | [`rescue_from Error, with: handler`](/guide/errors#map-an-exception-to-a-response) in a base action, inherited by subclasses; errors without a handler go to the error handler | Built in |
| `public/500.html` | [`Runcobo::ErrorHandler`](/guide/errors), optionally with a block that writes the response | Built in |
| `render json:` | `render_json(...)`, or a Jbuilder template with `render` | Built in |
| `head :no_content` | `render_empty status_code: 204` | Built in |
| `redirect_to` | `redirect(url)` | Built in |
| `send_file` / `send_data` | `render_file(path, content_type:)` / `render_body(body, content_type:)` | Built in |
| `ActionController::Live`, SSE | `stream do \|events\| … end` ([Real-time](/guide/realtime)) | Built in |
| `request`, `response`, `response.headers[...]` | `request`, `response`, `response.headers[...]` | Built in |
| `request.raw_post` | [`raw_body`](/guide/uploads) | Built in |
| Default security headers | Set them in a `before` filter ([Security](/guide/security)) | Yours |
| `cookies[:theme] = "dark"`, `cookies[:theme]` | `cookies.set :theme, "dark"`, `cookies.get?(:theme)` ([Cookies](/guide/cookies#cookies)) | Built in |
| `cookies.encrypted`, `cookies.signed` | `cookies.encrypted.set` / `get?`; no signed cookies | Built in |
| `session[:user_id] = id`, `reset_session` | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, `session.clear` ([Session](/guide/cookies#session)); no `flash` | Built in |
| `protect_from_forgery` | Automatic when an action uses `session` on a non-GET request; not needed for header auth; with a cookie of your own, [check `Origin`](/guide/security#cookies-and-forms) in a `before` filter | Built in |
| `authenticate_with_http_token` | Read `Authorization` in a `before` filter in the base action, like the blog's `authenticate` ([Security](/guide/security#check-who-is-asking)) | Yours |
| `respond_to` formats | One response per action; a separate action per format | Built in |
| `kaminari`, `pagy` | [`Runcobo::Pagination`](/guide/pagination); `Runcobo::CursorPagination` for pagy `:keyset` | Built in |
| Body size limits (Rack) | [Body size limit](/guide/uploads#change-the-size-limit) and upload limits | Built in |

## Views (Action View)

| Rails | Runcobo | Kind |
| --- | --- | --- |
| `jbuilder` | [Jbuilder](/guide/views#jbuilder), compiled; templates go in `src/views/<area>/` | Built in |
| `@instance` variables in views | The action's local variables | Built in |
| Partials with `locals:` | `json.partial! "posts/partials/post", post: post`, declared with `# locals:` | Built in |
| ERB, layouts | [ECR](/guide/views#ecr) templates (`render engine: :ecr`) with layouts that print `<%= yield_content %>`, or [Water](/guide/views#water) | Built in |
| `render partial:` in ERB | `<%= partial "posts/partials/post" %>`; it sees the template's variables, so no `locals:` | Built in |
| ERB's auto-escaping, `h` | `<%= h(post.title) %>`: ECR prints values as they are; Water escapes text | Built in |
| View helpers | Plain methods, or locals computed in the action | Yours |
| Form helpers | Write the HTML in ECR or Water | Yours |
| Asset pipeline, importmap | Build assets with your front-end tools; serve them as static files | Yours |
| `t(...)`, `l(...)` in views | [`I18n.t("full.key")`](/guide/i18n), `I18n.l_date` / `l_time` / `l_number`; no relative keys (`t(".title")`) | Built in |

## Data (Active Record)

| Rails | Runcobo | Kind |
| --- | --- | --- |
| Models | Named SQL queries turned into typed methods on `store` by [crsql](/guide/database) | Built in |
| `Post.find(id)` | `store.get_post?(id:)` gives `nil` for a missing row; `store.get_post(id:)` raises | Built in |
| `where`, `order`, scopes | A named query per use; [optional filters](/guide/query-recipes#optional-filters) in SQL | Built in |
| Associations (`post.comments`) | A `JOIN`, or a second query (`store.list_comments_for_post(post_id:)`) | Built in |
| `includes` / `preload` | A batch query with `ANY(...)` and `group_by` ([N+1](/guide/n-plus-one)) | Built in |
| `update`, `update_columns` | `UPDATE … RETURNING`; [partial updates](/guide/query-recipes#partial-updates) keep "not sent" apart from `null` | Built in |
| `counter_cache`, aggregates | `COUNT(*)` queries, or a column you update in the same transaction | Built in |
| `transaction do` | `store.transaction do \|tx\| … end` | Built in |
| Model validations | Input rules in contracts; data rules as database constraints | Built in |
| Callbacks | Explicit calls in the action; SQL defaults and triggers | Yours |
| `enum` | A string or integer column, `allowed_values:` in the contract | Built in |
| STI, polymorphic associations | A type column and queries per type | Yours |
| `has_secure_password`, `bcrypt` | `Crypto::Bcrypt::Password` | Stdlib |
| Encrypted attributes | Encrypt with [`MessageEncryptor`](/guide/cookies#links-that-can-t-be-forged) in the action before saving | Built in |
| `db/migrate/*.rb` | SQL files in `db/migrations/` with `-- migrate:up` / `-- migrate:down` | Built in |
| `rails generate migration` | `bin/cobo db new create_comments`: an empty migration named with the UTC time | Built in |
| `rails db:create db:migrate` | `bin/cobo db prepare` | Built in |
| `rails db:migrate` | `bin/cobo db migrate` | Built in |
| `db:rollback` | `bin/cobo db rollback`, or `bin/cobo db rollback production`; `bin/cobo db verify` replays every rollback | Built in |
| `db:migrate:status` | `bin/cobo db status` | Built in |
| `schema.rb` | The migrations; `bin/cobo db snapshot` writes a read-only reference | Built in |
| `db/seeds.rb` | `seed_command` in `runcobo.yml`, run by `bin/cobo db seed` | Built in |

## Other frameworks in Rails

| Rails | Runcobo | Kind |
| --- | --- | --- |
| Action Cable | [WebSockets](/guide/realtime#websockets) with `ws`; broadcasting with a hub and PostgreSQL `LISTEN`/`NOTIFY` | Built in |
| Active Storage | [`upload` / `uploads`](/guide/uploads) save files; storage and variants are yours | Built in |
| Active Job, Solid Queue | [Slate](/guide/jobs): jobs stored in your own database and enqueued in the same transaction as your writes. `bin/cobo add queue` sets it up; jobs run in a separate [worker](/guide/deployment#workers) | Shard |
| `perform_later`, `set(wait:)` | `Job.enqueue(store, ...)`, `Job.set(wait: 10.minutes).enqueue(store, ...)`; the arguments are `perform`'s typed parameters, checked at compile time | Shard |
| `enqueue_after_transaction_commit` | `Job.enqueue(tx, ...)` inside `store.transaction`: the job is stored only if the transaction commits | Shard |
| `retry_on`, `discard_on`, `limits_concurrency` | `retry 5`, `retry_on Error, attempts:, wait:`, `discard_on Error`; `unique` keeps one job per key; a worker group with `concurrency: 1` | Shard |
| Mission Control – Jobs | The `/jobs` dashboard that `cobo add queue` mounts, `bin/worker status`, `failed`, `retry ID...`, `prune --older-than 7d`, or plain SQL on the `slate_jobs` table | Shard |
| Recurring jobs, `config/recurring.yml`, `whenever`, `sidekiq-cron` | Slate's `setup.recurring` in `src/worker.cr`, with `every:` or `cron:`; each run is enqueued once however many workers run. Not `cobo task`, which runs only when you call it | Shard |
| Action Mailer, `mail` | An SMTP shard, called from a [Slate job](/guide/jobs): [`luckyframework/carbon`](https://github.com/luckyframework/carbon) (its SMTP adapter not updated since 2024) or [`arcage/crystal-email`](https://github.com/arcage/crystal-email) (not updated since 2024) | Shard |
| Action Mailbox, Action Text | Not provided | — |
| `Rails.cache` | Not provided; a Redis client such as [`jgaskins/redis`](https://github.com/jgaskins/redis) | Shard |
| I18n, `config/locales`, `rails-i18n` | [`Runcobo.i18n`](/guide/i18n), built on [`wout/rosetta`](https://github.com/wout/rosetta), declares the locales; translations are checked at compile time. Each request starts in the default locale — set `I18n.locale` in a `before` filter | Built in |
| `Rails.logger` | Crystal's `Log`; [access logs](/guide/logging) with request IDs | Stdlib |
| SQL in the log, `ActiveRecord: 3.2ms` | [`Runcobo::QueryLog`](/guide/logging#database-queries): query names at `debug`, `queries=N db_ms=X` on each request, repeated-query warnings | Built in |
| Active Support time helpers (`1.day.ago`) | `1.day.ago`, `Time.utc` | Stdlib |
| `MessageVerifier`, `MessageEncryptor`, `generates_token_for` | [`Runcobo::MessageVerifier`, `Runcobo::MessageEncryptor`](/guide/cookies#links-that-can-t-be-forged); `purpose:` is required | Built in |
| `ActiveSupport::Notifications` | Not provided | — |
| `rswag`, API docs | [`cobo openapi`](/guide/openapi), checked against the code and the tests | Built in |

## Testing and deployment

| Rails | Runcobo | Kind |
| --- | --- | --- |
| Minitest, RSpec, `rspec-rails`, `rails test` | Crystal's `spec`, run with `bin/cobo test` | Stdlib |
| Request specs | `dispatch` through the app's handlers ([Testing](/guide/testing)) | Built in |
| `rails db:test:prepare` | `bin/cobo test --prepare` | Built in |
| Fixtures, `factory_bot`, `faker` | No maintained shard; insert rows through your store in `before_each`, and truncate between examples | Yours |
| System tests (Capybara) | Not provided | — |
| Testing streams and WebSockets | [`runcobo/testing`](/guide/realtime#test-it) against a real server | Built in |
| `assert_enqueued_with`, `perform_enqueued_jobs` | `Slate::Testing.capture` and `Slate::Testing.perform_enqueued` ([Background Jobs](/guide/jobs)) | Shard |
| RuboCop, Standard | `crystal tool format`, and the [`crystal-ameba/ameba`](https://github.com/crystal-ameba/ameba) linter | Stdlib |
| Kamal, Capistrano | [`cobo add deploy`](/guide/deployment): releases, restarts without downtime, rollback | Built in |
| Thruster | Not needed; nginx, set up by `cobo add deploy`, sits in front | — |
| Docker | `cobo add deploy --docker` | Built in |

## Gems

Gems that aren't covered in the sections above:

| Gem | Replacement | Kind |
| --- | --- | --- |
| `pg`, `mysql2`, `sqlite3` | [`will/crystal-pg`](https://github.com/will/crystal-pg), [`crystal-lang/crystal-mysql`](https://github.com/crystal-lang/crystal-mysql), [`crystal-lang/crystal-sqlite3`](https://github.com/crystal-lang/crystal-sqlite3) — `cobo init` adds the one for your database | Shard |
| `dry-validation` | Contracts (`request_validation`) | Built in |
| `faraday`, `httparty` | `HTTP::Client` | Stdlib |
| `oj`, `json` | `JSON` | Stdlib |
| `jwt` | [`crystal-community/jwt`](https://github.com/crystal-community/jwt) | Shard |
| `circuitbox`, `stoplight` | [`Runcobo::CircuitBreaker`](/guide/errors#when-another-service-fails) | Built in |
| `devise` | Your own sign-in action, and a `before` filter that checks a token or the [session](/guide/cookies#session) | Yours |
| `pundit`, `cancancan` | `before` filters, or checks in the action | Yours |
| `sidekiq`, `good_job` | [Slate](/guide/jobs), with no Redis; [`hugopl/sidekiq.cr`](https://github.com/hugopl/sidekiq.cr) or [`mosquito-cr/mosquito`](https://github.com/mosquito-cr/mosquito) if you already run Redis | Shard |
| `redis` | [`jgaskins/redis`](https://github.com/jgaskins/redis) | Shard |
| `aws-sdk-s3` | [`taylorfinnell/awscr-s3`](https://github.com/taylorfinnell/awscr-s3) | Shard |
| `image_processing` (libvips) | [`naqvis/crystal-vips`](https://github.com/naqvis/crystal-vips) (not updated since 2024), or the pure-Crystal [`naqvis/crimage`](https://github.com/naqvis/crimage) | Shard |
| `mqtt` | [`spider-gazelle/crystal-mqtt`](https://github.com/spider-gazelle/crystal-mqtt) | Shard |
| `sentry-ruby` | [`Sija/raven.cr`](https://github.com/Sija/raven.cr) | Shard |
| `redcarpet`, `kramdown` | [`icyleaf/markd`](https://github.com/icyleaf/markd) | Shard |
| `dotenv-rails` | `runcobo.yml` sets development variables; [`gdotdesign/cr-dotenv`](https://github.com/gdotdesign/cr-dotenv) if you need `.env` | Built in |
| `bundler-audit` | No established tool; review `shard.lock` updates | Yours |
| `tzinfo-data` | `Time::Location.load` reads the system's zoneinfo; install `tzdata` in containers, or point `TZDIR` at a `zoneinfo.zip` | Stdlib |
| `debug`, `pry` | `pp`, `bin/cobo console`, and the `debugger` macro with LLDB | Stdlib |

::: info About shard activity
Notes such as "not updated since 2024" describe each shard's repository as checked in December 2026.
:::

## Migrating with an AI assistant

Give the assistant four things: this page, [Coming from Rails](/migrate/rails), the project's `AGENTS.md` (written by `cobo init`) and the Rails code. Then move one area at a time:

1. **Inventory.** List every route from `rails routes`, and every gem from the `Gemfile` with its row in the tables above.
2. **Schema.** Turn `schema.rb` or the migrations into SQL migrations; check them with `bin/cobo db verify`.
3. **Queries.** For each controller method, write the named queries it needs and run `bin/cobo generate`.
4. **Endpoints.** One action, contract and template per route; strong parameters and model validations become the contract.
5. **Cross-cutting code.** Filters for authentication and authorization, `CORSHandler` for CORS, workers for jobs and mail.
6. **Tests.** Port request specs to `dispatch`; with [OpenAPI](/guide/openapi) on, `bin/cobo test` also checks every response against its declaration.

Tell the assistant to stop and ask at rows marked **Yours** or **Shard**. Those are your decisions, not translations.
