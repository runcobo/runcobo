---
description: Answer expected errors, map exceptions to responses in one place, and know what happens to the ones you didn't expect.
---

# Error Handling

Most errors need no code. Bad input gets a `422`, an unknown address a `404`, and a bug a plain `500` with the details in your log.

| What happened | The client gets | Change it with |
| --- | --- | --- |
| [Invalid input](/guide/contracts#error-responses) | `422`, `400`, `413` or `415`, with a list of errors | [`render_validation_errors`](/guide/contracts#change-the-error-body) |
| [Too many requests](/guide/security#rate-limiting) | `429` | `rate_limited` |
| [An exception you expect](#map-an-exception-to-a-response) | What you decide | `rescue_from` |
| [Any other exception](#exceptions-you-didn-t-expect) | `500` as plain text | `Runcobo::ErrorHandler.new { ... }` |
| [No matching route](#no-matching-route) | `404` as plain text | `Runcobo::RouteNotFoundHandler.new { ... }` |

## Answer expected errors

"Not found" and "already taken" are part of your API. Return them like any other response:

```crystal
get "/posts/:id", :show_post do
  input = validate(ShowPostContract)
  if post = store.get_post?(id: input.id)
    render
  else
    render_json({error: "post_not_found"}, status_code: 404)
  end
end
```

Where you can, let the query say it. The blog's `CreateComment` inserts only if the post exists, so `store.create_comment?` returns `nil` instead of raising a foreign key error.

### Errors only the database can find

To refuse an email address that's already there, let the unique index decide, and rescue its error in the action:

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

`Blog::Store` can also tell a `deadlock?(error)` and a `lock_timeout?(error)`. Raise everything else again, so real failures are still reported.

## Map an exception to a response

When the same exception can come from many actions, handle it once, in a base action:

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

Now any action can stop with a `404`, and the code after it reads straight down:

```crystal
get "/posts/:id", :show_post do
  input = validate(ShowPostContract)
  post = store.get_post?(id: input.id) || raise Blog::NotFound.new("post")
  comments = store.list_comments_for_post(post_id: post.id)   # post can't be nil here
  render
end
```

The handler is a method of the action, so it can use `render`, `I18n.t` and your helpers.

- It covers the action and its filters. Subclasses inherit it, and can add their own.
- When several match, the last one declared wins. Declare general exceptions first.
- Anything the action already set is discarded, except the request ID and CORS headers.
- A handled exception is logged at `debug`. If the handler answers with a `5xx`, it's logged as an error.
- Name the exceptions you expect. `rescue_from Exception` doesn't compile, because it would hide your bugs.
- With [OpenAPI](/guide/openapi) on, declare the status, or your specs will report it.

::: tip Don't map `DB::NoResultsError` to a `404`
Every `:one` query raises it when there's no row, including one that should always find its row. You'd answer `404` for a bug.
:::

## Exceptions you didn't expect

Everything else reaches `Runcobo::ErrorHandler`, which

1. logs it once, with the request ID, method and path,
2. throws away what the action had written, so no half-finished response goes out,
3. sends `500 Internal Server Error`, with the `X-Request-Id` the client can quote to you.

The client never sees the exception's message.

To send JSON instead, give the handler a block in `src/main.cr`. The status is already `500`; you may change it:

```crystal [src/main.cr]
error_handler = Runcobo::ErrorHandler.new do |context, error|
  context.response.content_type = "application/json"
  {error: "internal_error", request_id: context.request.request_id}.to_json(context.response)
end
```

Put it in the [handler list](/guide/server#handlers) in place of `Runcobo::ErrorHandler.new`. Always keep one there. Without it, Crystal's server answers with a `500` that has no request ID and no CORS headers, so a browser reports a CORS problem instead of the error.

If the response is already on its way, as in a long download, the status can't change any more. The connection is closed, so the client notices that something is missing.

## No matching route

```crystal
not_found = Runcobo::RouteNotFoundHandler.new do |context|
  context.response.status_code = 404
  context.response.content_type = "application/json"
  context.response.print(%({"error":"route_not_found"})) unless context.request.method == "HEAD"
end
```

It goes last in the handler list. In development, `GET /` shows the welcome page until you write an action for it.

## When another service fails

If a payment provider stops answering, every request that calls it waits for a timeout. `Runcobo::CircuitBreaker` stops calling it for a while instead:

```crystal [src/payments.cr]
module Blog
  PAYMENTS = Runcobo::CircuitBreaker.new("payments", failures: 5, cool_down: 30.seconds)
end
```

```crystal
Blog::PAYMENTS.call { HTTP::Client.post(url, body: payload) }
```

After 5 exceptions in a row it opens, and `call` raises `Runcobo::CircuitBreaker::Open` at once. After 30 seconds it lets one call through: if that works, everything is back to normal, and if not, it waits again. Only exceptions count, so raise one inside the block for a bad status.

Answer with a `503`:

```crystal [src/actions/base_action.cr]
abstract class Blog::BaseAction < ::BaseAction
  rescue_from Runcobo::CircuitBreaker::Open, with: service_unavailable

  private def service_unavailable(error : Runcobo::CircuitBreaker::Open)
    response.headers["Retry-After"] = error.retry_after.total_seconds.ceil.to_i.to_s
    render_json({error: "service_unavailable"}, status_code: 503)
  end
end
```

`state` is `:closed`, `:open` or `:half_open`, and `reset` closes it. Each process keeps its own count.
