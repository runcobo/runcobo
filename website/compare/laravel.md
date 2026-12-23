---
description: Laravel → Runcobo, section by section. Find the Laravel way you know and read the Runcobo way next to it.
outline: [2, 2]
---

# Laravel → Runcobo Cheat Sheet

Every row is one job, the Laravel way and the Runcobo way. Sections follow the [Runcobo Cheat Sheet](/guide/cheatsheet), so the two pages line up. Compared: Laravel 13 with Eloquent, Runcobo 3.6.

## New project

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Create | `laravel new blog` | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | `composer install` | `shards install` (also builds `bin/cobo`) |
| Pick a database | `DB_CONNECTION` in `.env` (SQLite by default) | `bin/cobo init` (PostgreSQL), or `--database mysql`, `sqlite`, `none` |
| Run in development | `composer run dev` | `bin/cobo dev` |

See [Installation](/guide/installation).

## Commands

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Run and restart on change | `composer run dev` (PHP reloads each request) | `bin/cobo dev` |
| List routes | `php artisan route:list` | `bin/cobo routes` |
| Run tests | `php artisan test` | `bin/cobo test` |
| Migrate | `php artisan migrate` | `bin/cobo db migrate` |
| Generate data-access code | — (Eloquent reads the schema at runtime) | `bin/cobo generate` |
| Open a console | `php artisan tinker` | `bin/cobo console` |
| Run a script with the app | An Artisan command | `bin/cobo runner FILE` |
| Run a project task | `php artisan NAME`, an Artisan command | `bin/cobo task run NAME`, from `runcobo.yml` |

See the [CLI reference](/cli/).

## An endpoint's files

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Group code | `app/Http/Controllers`, `app/Models` | By business area: `src/actions/posts.cr` |
| One endpoint | A controller method, or an invokable controller | `post "/posts", :create_post do` in that file |
| Its input | A Form Request, `php artisan make:request` | `src/contracts/posts/create_post_contract.cr` |
| Its JSON | An API Resource, `php artisan make:resource` | `src/views/posts/create_post.jbuilder` |
| Wiring | `routes/api.php` | `require "./actions/**"` and `"./contracts/**"` in `src/app.cr` |

See [Project Structure](/guide/project-structure).

## Action

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Handle a request | `public function store(StorePostRequest $request)` | `post "/posts", :create_post do ... end` in `Posts` |
| Read typed input | `$request->validated()`, an array | `input = validate(CreatePostContract)`, typed |
| Read a header | `$request->header('X-Key')` | `request.headers["X-Key"]?` |
| Raw body | `$request->getContent()` | `raw_body` |
| Get a service | Type-hint it; the service container injects it | `store` and other methods on the base action |
| Request ID | Your own middleware | `request.request_id`, also sent as `X-Request-Id` |
| Full URL | `$request->fullUrl()` | `request.url`, with the scheme and host from trusted proxies |

```php
// Laravel
public function store(StorePostRequest $request)
{
    $post = Post::create($request->validated());

    return (new PostResource($post))
        ->response()
        ->setStatusCode(201);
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

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Declare | `Route::get('/posts/{post}', [PostController::class, 'show'])` | `get "/posts/:id", :show_post do` |
| Other methods | `Route::post`, `put`, `patch`, `delete`, `options` | `post`, `put`, `patch`, `delete`, `options`, `head` |
| Prefix | `Route::prefix('admin')->group(...)` | Write the full path on each action |
| Path variable | `{post}`, often bound to a model | `required :id, Int64` in the contract |
| Query parameter | `$request->query('page')` | `optional :page, Int32` in the contract |
| WebSocket | Laravel Reverb with broadcasting | `ws "/chat/:room"` |
| Health check | `GET /up`, built in | `GET /healthcheck`, built in |

See [Routing](/guide/routing).

## Contract

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Declare input | `rules()` in a Form Request | `schema do ... end` in a `RequestValidation::Contract` |
| Required, not blank | `'title' => ['required']` | `required :title, String, filled: true` |
| Length | `'max:200'` | `max_size: 200` |
| Number range | `'integer', 'min:1', 'max:100'` | `gteq: 1, lteq: 100` |
| Fixed values | `Rule::in(['newest', 'oldest'])` | `allowed_values: ["newest", "oldest"]` |
| Optional | `'nullable'` or `'sometimes'` | `optional :title, String` → `String?` |
| Nested object | Dot keys: `'shipping.city' => [...]` | `required :shipping, AddressContract` |
| Cross-field check | `'confirmed'`, or the `after()` method | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Left out of `validated()`; `#[FailOnUnknownFields]` rejects them | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | `$request->has('bio')` | `input.bio_present?` |
| On failure | `422` with `message` and an `errors` map, for JSON requests | `422` with every error: `source`, `path`, `code`, `params` |
| Custom error body | Override `failedValidation()`, or render it in `withExceptions` | Override `render_validation_errors` in the base action |

See [Request Contracts](/guide/contracts).

## Responses

| Task | Laravel | Runcobo |
| --- | --- | --- |
| JSON | Return a model, an array or an API Resource | `render` (template) or `render_json(value)` |
| Status | `response()->json($data, 201)` | `status_code: 201` |
| Text | `response('pong')` | `render_plain "pong"` |
| File | `response()->download($path, $name)` | `render_file path, content_type:, filename:` |
| Redirect | `redirect('/posts')` | `redirect "/posts"` |
| No body | `response()->noContent()` | `render_empty status_code: 204` |
| Header | `->header('X-Key', ...)` | `response.headers[...]`, before rendering |

See [Responses](/guide/responses).

## Filters

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Run before handlers | Middleware: code before `$next($request)` | `before: authenticate` on an action |
| Run after | Code after `$next($request)` | `after: record_view` on an action |
| Stop the request | Return a response instead of calling `$next` | Render, then `return byebye` |
| Protect a group | `Route::middleware('auth:sanctum')->group(...)` | `before authenticate` at the top of the class |
| Exempt one endpoint | `->withoutMiddleware(...)` | `skip: authenticate` on the action |

See [Filters](/guide/filters).

## SQL queries

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Data access | Eloquent models, or the query builder | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | `Post::find($id)` → model or `null` | `store.get_post?(id:)` → row or `nil` |
| Must exist | `Post::findOrFail($id)` → `404` | `store.get_post(id:)` raises if missing |
| Custom query | Query builder, or `DB::select('...')` | `-- name: ListPosts :many`, checked by `bin/cobo generate` |
| Rows changed | `update()` returns the count | `:execrows` → `Int64` |
| Transaction | `DB::transaction(function () { ... })` | `store.transaction do \|tx\| ... end` |
| N+1 | `with('comments')`, `Model::preventLazyLoading()` | One query with `ANY(...)`, then `group_by` |
| SQL log | `DB::listen(...)` | `Runcobo::QueryLog.observer` |

See [Database Access](/guide/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

## Migrations

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Tool | Laravel migrations, in PHP | dbmate, through `bin/cobo db` |
| File | `database/migrations/2026_12_04_000002_create_comments_table.php` | `db/migrations/20261204093547_create_comments.sql` |
| New migration | `php artisan make:migration create_comments_table` | `bin/cobo db new create_comments` |
| Rollback | `down()` in the same file; `php artisan migrate:rollback` | `-- migrate:down` in the same file; `bin/cobo db rollback` |
| Status | `php artisan migrate:status` | `bin/cobo db status` |
| Check rollbacks | — | `bin/cobo db verify` |

See [Migrations](/cli/database).

## Templates

| Task | Laravel | Runcobo |
| --- | --- | --- |
| JSON shape | An API Resource's `toArray()` | A `.jbuilder` file named after the action |
| Reuse a shape | Nest one Resource in another | `json.partial! "posts/partials/post", post: post` |
| HTML | Blade | ECR (`.ecr`) or Water (`.water`), compiled in |
| HTML partial | `@include('posts.post')`, or a Blade component | `<%= partial "posts/partials/post" %>`, sees the template's variables |
| Escape HTML | Blade escapes echoed values | Water escapes text; in ECR write `<%= h(post.title) %>` |
| Layout | Blade components, or `@extends` | `layout "application"` and `yield_content` |
| Missing template | Error at request time | Compile error |

See [Views](/guide/views).

## I18n

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Declare locales | `APP_LOCALE` and `APP_FALLBACK_LOCALE` | `Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])` |
| Files | `lang/<locale>/*.php` or `lang/<locale>.json` | `config/locales/app.<locale>.yml` |
| Translate | `__('posts.title')` | `I18n.t("posts.title")` |
| Arguments | `:author` named, filled at runtime | `%{author}` named, checked at compile time |
| Plurals | `trans_choice(...)` with `\|`-separated forms | `zero`/`one`/`other` keys + `count:` |
| Pick the locale | `App::setLocale(...)` in middleware | `I18n.locale = request.preferred_locale(...)` in a `before` filter |
| Missing key | Returns the key | Compile error |

See [Translations (I18n)](/guide/i18n).

## Background jobs

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Run later, in memory | `dispatch(...)->afterResponse()` | — |
| Durable queue | Queues; the `database` connection by default | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Define a job | `php artisan make:job`, with `handle()` | `class X < Slate::Job` with `def perform(post_id : Int64)` |
| Enqueue in a transaction | `->afterCommit()`, after the commit | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Delay | `->delay(now()->plus(minutes: 10))` | `Job.set(wait: 10.minutes).enqueue(...)` |
| Retries | `public $tries = 5;`, `$backoff` | `retry 5`, `retry_on`, `discard_on` |
| Recurring | `Schedule::job(...)` in `routes/console.php` | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Run workers | `php artisan queue:work` | `bin/cobo runner src/worker.cr`, or inside the web process |
| Dashboard | Horizon, for Redis queues | `/jobs`, mounted by `bin/cobo add queue` |

See [Background Jobs](/guide/jobs).

## Pagination

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Read page input | `?page=` is read for you | `optional :page, Int32` + `optional :per_page, Int32` |
| Query | `Post::paginate(15)` | `store.list_posts(row_limit:, row_offset:)` |
| Offset math | Done for you | `Runcobo::Pagination.new(input.page, input.per_page)` |
| Cursor pages | `cursorPaginate()` | `Runcobo::CursorPagination.new(input.cursor, input.per_page)`, then `cursor.get?(:id, Int64)` and `cursor.next(rows) { \|row\| {id: row.id} }` |
| Total | Included by `paginate()` | A `COUNT(*)` query |

See [Pagination](/guide/pagination).

## OpenAPI

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Library | A package such as Scramble or L5-Swagger | Built in: `bin/cobo add openapi` |
| Generate | From code or annotations, by the package | `bin/cobo openapi`, no app or database needed |
| Describe a field | Docblocks or attributes | `field :title, desc: "...", eg: "..."` in an `openapi` block |
| Describe an endpoint | Docblocks or attributes | `summary "..."` in the action's `openapi` block |
| Swagger UI | Served by the package | `/docs`, while OpenAPI is on |

See [OpenAPI Documents](/guide/openapi).

## Cookies and signed tokens

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Session | `session(...)`, stored in a driver such as the database | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Set a cookie | `->cookie('name', $value)`, encrypted by default | `cookies.set :name, value`, or `cookies.encrypted.set` |
| Read a cookie | `$request->cookie('name')` | `cookies.get?(:name)`, or `cookies.encrypted.get?(:name)` |
| Signed token | Signed URLs, or your own HMAC | `Runcobo::MessageVerifier#generate` / `verify?` |
| Encrypted token | `Crypt::encryptString(...)` | `Runcobo::MessageEncryptor` |

See [Cookies & Sessions](/guide/cookies).

## Security

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Authentication | Sanctum, or a starter kit | A `before` filter on a base action |
| CORS | `config/cors.php` | `Runcobo::CORSHandler.new(origins: [...])` |
| CSRF | On by default for `web` routes | Automatic when an action uses `session` on a non-GET request; otherwise check `Origin` in a `before` filter |
| Security headers | Your own middleware | Set them in a `before` filter |
| Behind a proxy | `$middleware->trustProxies(at: [...])` | `Runcobo::ProxyConfig.new(trusted_proxies: [...])` |
| Rate limiting | The `throttle` middleware and `RateLimiter::for` | `rate_limit: {to: 10, within: 1.minute}` on an action |

See [Security](/guide/security).

## Server

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Server | PHP-FPM behind nginx, or Octane | Crystal's `HTTP::Server`, `Runcobo.start` |
| Port | Set on nginx, or `php artisan serve --port=8080` | `PORT=8080`, or `Runcobo.start(port: 8080)` |
| Middleware | `$middleware->append(...)` in `bootstrap/app.php` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | The service container | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Map an exception to a status | `$exceptions->render(fn (NotFound $e) => ...)` in `withExceptions` | `rescue_from` in a base action |
| Unhandled error | `withExceptions` in `bootstrap/app.php` | `Runcobo::ErrorHandler`, optionally with a block |
| Failing service | Not built in; a package | `Runcobo::CircuitBreaker.new("payments").call { ... }` |
| Static files | `public/`, served by the web server | `Runcobo::StaticFiles.new("/assets", directory: "public")` |
| Log level | `LOG_LEVEL` | `Log.setup_from_env` + `LOG_LEVEL` |

See [Server & Middleware](/guide/server).

## Real-time and uploads

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Server-sent events | `response()->eventStream(...)` | `stream do \|events\| ... end` |
| WebSocket | Reverb with broadcasting | `websocket do \|socket\| ... end` on a `ws` route |
| Upload | `$request->file('file')->store(...)` | `upload("file")` |
| Size limit | `upload_max_filesize` in `php.ini`, plus a `max:` rule | Override `max_request_body_size` on the action |

See [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

## Configuration and deployment

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Settings | `.env` and `config/*.php` | Environment variables; `runcobo.yml` for `cobo` |
| Secrets | `.env`, or encrypted `.env` files | Environment variables |
| Build | No build; ship the source and `vendor/` | `crystal build src/main.cr --release` → one native binary |
| Container | PHP, extensions and a web server | A small image with one binary |
| Deploy scripts | Laravel Cloud, Forge, or your own | `bin/cobo add deploy`, or `--docker` |
| Migrate in production | `php artisan migrate --force` | `bin/cobo db migrate production` |
| Console or task in production | `php artisan tinker` on a server | `bin/cobo console production`, `bin/cobo task run NAME production` |

See [Deployment](/guide/deployment).

## Testing

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Request test | `$this->postJson('/posts', [...])->assertCreated()` | `dispatch("POST", "/posts", body, json_headers)` |
| Full app | Feature tests, with Pest or PHPUnit | `dispatch` through `Blog::RouteHandler`, with `TEST_STORE` |
| Test database | The `RefreshDatabase` trait | `bin/cobo test --prepare` |
| Jobs | `Queue::fake()` + `Queue::assertPushed(...)` | `Slate::Testing.capture` |

See [Testing](/guide/testing).
