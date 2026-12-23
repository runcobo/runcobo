---
description: How Runcobo responds to validation failures, unhandled exceptions and unknown routes, and how to customize each.
---

# Error Handling

Runcobo distinguishes these kinds of failure:

| Situation | Default response | Customize with |
| --- | --- | --- |
| Invalid input | `422`/`400`/`413`/`415` with a JSON `errors` list | `render_validation_errors` — see [Request Contracts](/guide/contracts#customizing-the-response) |
| A cross-site form that uses [`session`](/guide/security#csrf-and-cookies) | `403` with a `cross_site_request` error in the same list | `render_validation_errors` |
| A known exception | `500`, like any unhandled exception | `rescue_from` in a base action |
| Over a [rate limit](/guide/security#rate-limiting) | `429` with `Retry-After` | override `rate_limited` |
| Unhandled exception | `500` with `500 Internal Server Error` as plain text | `Runcobo::ErrorHandler.new { ... }` |
| No matching route | `404` with body `404` | `Runcobo::RouteNotFoundHandler.new { ... }` |

`rescue_from` and `Runcobo::ErrorHandler` work together; keep both:

| | `rescue_from` | `Runcobo::ErrorHandler` |
| --- | --- | --- |
| Catches | The exceptions you name, raised in an action or its filters | Everything else: bugs, exceptions in other handlers such as `RouteHandler#build_action` or your middleware, and exceptions raised by a `rescue_from` handler |
| Responds | What the handler renders, usually a `4xx` | `500`, or what its block renders |
| Logs | At `debug`; at `error` when the response is `5xx` | At `error`, with the status sent |
| Keeps | The request ID and CORS headers | The request ID and CORS headers |

Without `Runcobo::ErrorHandler`, Crystal's server answers the `500` itself: it drops every header, including `X-Request-Id` and the CORS headers, so a browser reports a CORS failure instead of the error, and the exception is logged twice.

## Expected errors: respond explicitly

Errors that are part of your API — "not found", "already taken", "not allowed" — should be ordinary responses, not exceptions:

```crystal
get "/posts/:id", :show_post do
  input = validate(ShowPostContract)
  if post = store.get_post?(id: input.id)
    comments = store.list_comments_for_post(post_id: post.id)
    render
  else
    render_json({error: "post_not_found"}, status_code: 404)
  end
end
```

Where you can, let the query express the error. The blog's `CreateComment` inserts only when the post exists, so `store.create_comment?` returns `nil` for a missing post and the action answers `404` — no foreign key error to catch.

When a constraint can only be checked by the database, rescue the exception inside the action and ask the generated store what it was: `Blog::Store.unique_violation?(error)`, `deadlock?(error)` and `lock_timeout?(error)` check the database's error code. Here, a newsletter signup (not part of the blog) stores each address once, in a `subscribers` table whose `email` column is `UNIQUE`:

```sql [db/queries/subscribers.sql]
-- name: CreateSubscriber :one
INSERT INTO subscribers (email) VALUES (sqlc.arg(email))
RETURNING id, email;
```

```crystal [src/contracts/subscribers/create_subscriber_contract.cr]
class Subscribers::CreateSubscriberContract < RequestValidation::Contract
  schema do
    required :email, String, filled: true, strip: true, max_size: 254
  end
end
```

```crystal [src/actions/subscribers.cr]
abstract class Subscribers < Blog::BaseAction
  post "/subscribers", :create_subscriber do
    input = validate(CreateSubscriberContract)
    subscriber = store.create_subscriber(email: input.email)
    render status_code: 201
  rescue error : PQ::PQError
    raise error unless Blog::Store.unique_violation?(error)
    render_json({error: "already_subscribed"}, status_code: 409)
  end
end
```

```crystal [src/views/subscribers/create_subscriber.jbuilder]
json.id subscriber.id
```

Re-raise everything you don't handle, so real failures still reach the error handler below.

## Known exceptions: `rescue_from`

When the same exception can come out of many actions, such as a permission check in a shared helper or a constraint every insert can hit, map it to a response once, in a base action:

```crystal [src/actions/base_action.cr]
class Blog::Forbidden < Exception
end

abstract class Blog::BaseAction < ::BaseAction
  rescue_from Blog::Forbidden, with: forbidden

  private def forbidden(error : Blog::Forbidden)
    render_json({error: "forbidden"}, status_code: 403)
  end
end
```

- The handler is a method of the action, so it renders with `render_json`, a template or `I18n.t` like the action does. It gets the exception.
- It covers exceptions raised in the action and in its `before` and `after` filters. Invalid input still goes to `render_validation_errors`.
- Subclasses inherit the handlers. A subclass's handlers are tried before its parent's, and a later `rescue_from` before an earlier one, so declare general exceptions first and specific ones after them. In a class that holds actions, write `rescue_from` above them; below one is a compile error.
- The handler starts from a clean response, as the error handler below does: headers and output the action wrote are discarded, the request ID and CORS headers are kept.
- An exception without a handler, one raised after the response headers were sent, and one raised by the handler itself go on to the error handler.
- `rescue_from Exception` doesn't compile, nor does a class that isn't an exception: name the exceptions you expect, so unknown failures are still logged as errors.
- A handled exception is logged at `debug`. If the handler responds with a `5xx`, or renders nothing and leaves the reset `500`, it is logged at `error`, like an unhandled one.
- Declare the status for [OpenAPI](/guide/openapi): `response 403` in the action's `openapi` block, or once for every action under `default_responses` in `config/openapi/openapi.yml`. Otherwise the OpenAPI checks in your specs report it as undeclared.

### A 404 from any action

The same works for "not found". Raise your own exception with the resource's name, and let one handler answer:

```crystal [src/actions/base_action.cr]
class Blog::NotFound < Exception
  getter resource : String

  def initialize(@resource : String)
    super("#{resource} not found")
  end
end

abstract class Blog::BaseAction < ::BaseAction
  rescue_from Blog::NotFound, with: not_found

  private def not_found(error : Blog::NotFound)
    render_json({error: "#{error.resource}_not_found"}, status_code: 404)
  end
end
```

```crystal [src/actions/posts.cr]
get "/posts/:id", :show_post do
  input = validate(ShowPostContract)
  post = store.get_post?(id: input.id) || raise Blog::NotFound.new("post")
  comments = store.list_comments_for_post(post_id: post.id)   # post is a GetPostRow here, not nil
  render
end
```

The compiler knows `post` isn't `nil` after `|| raise`. Don't map `DB::NoResultsError` from `get_post` to a `404` instead: every `:one` query raises it, so a query that should always find its row would answer `404` rather than report the bug, and the body couldn't say what wasn't found.

## A failing service: circuit breaker

When a service you call, such as payments or SMS, starts failing, `Runcobo::CircuitBreaker` stops calling it for a while, so requests fail at once instead of each waiting for a timeout:

```crystal [src/payments.cr]
module Blog
  PAYMENTS = Runcobo::CircuitBreaker.new("payments", failures: 5, cool_down: 30.seconds)
end
```

```crystal
Blog::PAYMENTS.call { HTTP::Client.post(url, body: payload) }
```

- After `failures` exceptions in a row the breaker opens: `call` raises `Runcobo::CircuitBreaker::Open` without running the block. A success in between starts the count again.
- Once `cool_down` has passed, it lets one call through. If that call succeeds the breaker closes; if it fails, it opens for another `cool_down`.
- Any exception from the block counts as a failure. To count a bad status too, raise on it inside the block.
- `Open#retry_after` says how long is left. `state` returns `:closed`, `:open` or `:half_open`, and `reset` closes it.
- State is kept in memory, so each process counts its own failures.

Answer an open breaker with a `503` in a base action:

```crystal [src/actions/base_action.cr]
abstract class Blog::BaseAction < ::BaseAction
  rescue_from Runcobo::CircuitBreaker::Open, with: service_unavailable

  private def service_unavailable(error : Runcobo::CircuitBreaker::Open)
    response.headers["Retry-After"] = error.retry_after.total_seconds.ceil.to_i.to_s
    render_json({error: "service_unavailable"}, status_code: 503)
  end
end
```

## Unhandled exceptions

Any exception that escapes an action is caught by `Runcobo::ErrorHandler`, which:

1. logs it once at `error` level, with the request ID, method and path,
2. **discards** everything the action had already set — headers, cookies and buffered output — so half-written responses never reach the client,
3. responds `500 Internal Server Error`, keeping the `X-Request-Id` header so the client can quote it in a bug report, and the CORS headers (`Access-Control-*`, `Vary`) so a browser can read the error.

Exception messages are never sent to the client.

### A custom error body

Pass a block to render your own response. The response has already been reset and its status set to `500`:

```crystal [src/main.cr]
error_handler = Runcobo::ErrorHandler.new do |context, error|
  context.response.content_type = "application/json"
  {error: "internal_error", request_id: context.request.request_id}.to_json(context.response)
end

Blog::Store.open(ENV["DATABASE_URL"], observer: Runcobo::QueryLog.observer(Blog::Store)) do |store|
  Runcobo.start(handlers: [
    Runcobo::LogHandler.new,
    error_handler,
    Blog::RouteHandler.new(store),
    Runcobo::RouteNotFoundHandler.new,
  ] of HTTP::Handler)
end
```

You can also change the status — for example, to `503` for a known "maintenance" exception; the log line records the status the block chose. If the block itself raises, Runcobo logs that too and falls back to the plain-text `500`.

::: info Errors after streaming starts
Once response headers have been sent (for example while streaming a large file), the status can no longer change. In that case the error is logged and the connection is closed so the client sees an incomplete response rather than a silently truncated one.
:::

## Not found

Requests that match no route reach `Runcobo::RouteNotFoundHandler`, which responds `404` with the body `404`. (In development, a `GET /` that no action answers gets the welcome page instead.) Pass a block for a custom response:

```crystal
not_found = Runcobo::RouteNotFoundHandler.new do |context|
  context.response.status_code = 404
  context.response.content_type = "application/json"
  context.response.print(%({"error":"route_not_found"})) unless context.request.method == "HEAD"
end
```

Put it last in the handler list.
