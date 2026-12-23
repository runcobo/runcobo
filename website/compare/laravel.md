---
description: Know Laravel? The same endpoint in both frameworks, what works differently in Runcobo, and a table of common jobs side by side.
---

# Runcobo for Laravel Developers

Creating a post in both:

```php [Laravel]
public function store(StorePostRequest $request)
{
    $post = Post::create($request->validated());

    return (new PostResource($post))
        ->response()
        ->setStatusCode(201);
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

- **There are no models.** You write named SQL queries, and each becomes a typed method on `store`.
- **There's no service container.** The base action has methods such as `store`; add your own next to it.
- **A form request becomes a contract,** and its fields have types: `input.title` is a `String`.
- **An API Resource becomes a Jbuilder template,** a file named after the action.
- **The app is compiled.** `bin/cobo dev` rebuilds it when you save, and a wrong name in a template stops the build.

## Side by side

The jobs you already know in Laravel, and how you do them here. For more of the Runcobo side, see the [Cheat Sheet](/guide/cheatsheet). Compared: Laravel 13 with Eloquent, Runcobo 3.7.

### Get going

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Create a project | `laravel new blog` | `crystal init app blog`, add `runcobo` to `shard.yml` |
| Install dependencies | `composer install` | `shards install` (also builds `bin/cobo`) |
| Run in development | `composer run dev` | `bin/cobo dev` |
| List routes | `php artisan route:list` | `bin/cobo routes` |
| Run tests | `php artisan test` | `bin/cobo test` |
| Open a console | `php artisan tinker` | `bin/cobo console` |

More: [Installation](/guide/installation) and [the `cobo` commands](/cli/).

### Take a request

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Declare a route | `Route::get('/posts/{post}', [PostController::class, 'show'])` | `get "/posts/:id", :show_post do` |
| Read a path variable | `{post}`, often bound to a model | `required :id, Int64` in the contract |
| Read a query parameter | `$request->query('page')` | `optional :page, Int32` in the contract |
| Read a JSON body | `$request->validated()`, an array | `input = validate(CreatePostContract)`, typed |
| Required, not blank | `'title' => ['required']` | `required :title, String, filled: true` |
| Length | `'max:200'` | `max_size: 200` |
| Cross-field check | `'confirmed'`, or the `after()` method | `rule :password, :password_confirmation do ... end` |
| Unknown fields | Left out of `validated()`; `#[FailOnUnknownFields]` rejects them | Stripped; `validate(..., strict: true)` rejects them |
| Not sent vs `null` | `$request->has('bio')` | `input.bio_present?` |
| When input is invalid | `422` with `message` and an `errors` map, for JSON requests | `422` with every error: `source`, `path`, `code`, `params` |

More: [Routing](/guide/routing) and [Contracts](/guide/contracts).

### Send a response

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Send JSON | Return a model, an array or an API Resource | `render` (template) or `render_json(value)` |
| Set the status | `response()->json($data, 201)` | `status_code: 201` |
| Send no body | `response()->noContent()` | `render_empty status_code: 204` |
| Send a file | `response()->download($path, $name)` | `render_file path, content_type:, filename:` |
| Shape the JSON | An API Resource's `toArray()` | A `.jbuilder` file named after the action |
| Render HTML | Blade | ECR (`.ecr`) or Water (`.water`), compiled in |

More: [Responses](/guide/responses) and [Views](/guide/views).

### Around the endpoint

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Run code before an endpoint | Middleware: code before `$next($request)` | `before: authenticate` on an action |
| Stop the request | Return a response instead of calling `$next` | Render, then `return byebye` |
| Protect a group of endpoints | `Route::middleware('auth:sanctum')->group(...)` | `before authenticate` at the top of the class |
| Map an exception to a status | `$exceptions->render(fn (NotFound $e) => ...)` in `withExceptions` | `rescue_from` in a base action |
| Middleware | `$middleware->append(...)` in `bootstrap/app.php` | `HTTP::Handler` in the `handlers:` list |
| Dependency injection | The service container | A property on `HTTP::Server::Context`, set in `RouteHandler#build_action` |
| Rate limiting | The `throttle` middleware and `RateLimiter::for` | `rate_limit: {to: 10, within: 1.minute}` on an action |
| CORS | `config/cors.php` | `Runcobo::CORSHandler.new(origins: [...])` |

More: [Filters](/guide/filters), [Error Handling](/guide/errors), [Server & Middleware](/guide/server) and [Security](/guide/security).

### Work with data

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Data access | Eloquent models, or the query builder | Named SQL in `db/queries/*.sql`, compiled to typed methods |
| Find by id | `Post::find($id)` → model or `null` | `store.get_post?(id:)` → row or `nil` |
| Use a transaction | `DB::transaction(function () { ... })` | `store.transaction do \|tx\| ... end` |
| Avoid N+1 queries | `with('comments')`, `Model::preventLazyLoading()` | One query with `ANY(...)`, then `group_by` |
| Create a migration | `php artisan make:migration create_comments_table` | `bin/cobo db new create_comments` |
| Run migrations | `php artisan migrate` | `bin/cobo db migrate` |
| Turn a page number into an offset | Done for you | `Runcobo::Pagination.new(input.page, input.per_page)` |

More: [Database Access](/guide/database), [Migrations](/cli/database) and [Avoiding N+1 Queries](/guide/n-plus-one).

### Go further

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Store a session | `session(...)`, stored in a driver such as the database | `session.set :user_id, id`, `session.get?(:user_id, Int64)`, in an encrypted cookie |
| Queue a job | Queues; the `database` connection by default | [Slate](/guide/jobs), set up by `bin/cobo add queue`: tables in your own database |
| Enqueue in a transaction | `->afterCommit()`, after the commit | `Job.enqueue(tx, post_id: ...)` inside `store.transaction` |
| Recurring jobs | `Schedule::job(...)` in `routes/console.php` | `setup.recurring "digest", X, cron: "0 8 * * *"` in `src/worker.cr` |
| Translate | `__('posts.title')` | `I18n.t("posts.title")` |
| OpenAPI document | A package such as Scramble or L5-Swagger | Built in: `bin/cobo add openapi` |
| Swagger UI | Served by the package | `/docs`, while OpenAPI is on |
| Server-sent events | `response()->eventStream(...)` | `stream do \|events\| ... end` |
| WebSocket | Laravel Reverb with broadcasting | `ws "/chat/:room"` |
| Take an upload | `$request->file('file')->store(...)` | `upload("file")` |

More: [Cookies & Sessions](/guide/cookies), [Background Jobs](/guide/jobs), [Translations](/guide/i18n), [OpenAPI](/guide/openapi), [Real-time](/guide/realtime) and [Uploads](/guide/uploads).

### Test and ship

| Task | Laravel | Runcobo |
| --- | --- | --- |
| Request test | `$this->postJson('/posts', [...])->assertCreated()` | `dispatch("POST", "/posts", body, json_headers)` |
| Build for production | No build; ship the source and `vendor/` | `crystal build src/main.cr --release` → one native binary |
| Container image | PHP, extensions and a web server | A small image with one binary |
| Deploy scripts | Laravel Cloud, Forge, or your own | `bin/cobo add deploy`, or `--docker` |

More: [Testing](/guide/testing) and [Deployment](/guide/deployment).
