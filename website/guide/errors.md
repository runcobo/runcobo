---
description: How Runcobo responds to validation failures, unhandled exceptions and unknown routes, and how to customize each.
---

# Error Handling

Runcobo distinguishes three kinds of failure:

| Situation | Default response | Customize with |
| --- | --- | --- |
| Invalid input | `422`/`400`/`413`/`415` with a JSON `errors` list | `render_validation_errors` — see [Request Contracts](/guide/contracts#customizing-the-response) |
| Unhandled exception | `500` with `500 Internal Server Error` as plain text | `Runcobo::ErrorHandler.new { ... }` |
| No matching route | `404` with body `404` | `Runcobo::RouteNotFoundHandler.new { ... }` |

## Expected errors: respond explicitly

Errors that are part of your API — "not found", "already taken", "not allowed" — should be ordinary responses, not exceptions:

```crystal
call do
  input = validate(ShowPostContract)
  if post = store.get_post?(id: input.id)
    render_json({id: post.id, title: post.title})
  else
    render_json({error: "post_not_found"}, status_code: 404)
  end
end
```

Where you can, let the query express the error. The blog's `CreateComment` inserts only when the post exists, so `store.create_comment?` returns `nil` for a missing post and the action answers `404` — no foreign key error to catch.

When a constraint can only be checked by the database, rescue the exception inside `call` and check the PostgreSQL error code. Here, a newsletter signup (not part of the blog) stores each address once, in a `subscribers` table whose `email` column is `UNIQUE`:

```sql [db/queries/subscribers.sql]
-- name: CreateSubscriber :one
INSERT INTO subscribers (email) VALUES (sqlc.arg(email))
RETURNING id, email;
```

```crystal [src/actions/subscribers/create_subscriber_contract.cr]
class Subscribers::CreateSubscriberContract < RequestValidation::Contract
  schema do
    required :email, String, filled: true, strip: true, max_size: 254
  end
end
```

```crystal [src/actions/subscribers/create_subscriber.cr]
class Subscribers::CreateSubscriber < Blog::BaseAction
  post "/subscribers"

  call do
    input = validate(CreateSubscriberContract)
    subscriber = store.create_subscriber(email: input.email)
    render_json({id: subscriber.id}, status_code: 201)
  rescue error : PQ::PQError
    raise error unless error.field_message(:code) == "23505"   # unique_violation
    render_json({error: "already_subscribed"}, status_code: 409)
  end
end
```

Re-raise everything you don't handle, so real failures still reach the error handler below.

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

You can also change the status — for example, to `503` for a known "maintenance" exception. If the block itself raises, Runcobo logs that too and falls back to the plain-text `500`.

::: info Errors after streaming starts
Once response headers have been sent (for example while streaming a large file), the status can no longer change. In that case the error is logged and the connection is closed so the client sees an incomplete response rather than a silently truncated one.
:::

## Not found

Requests that match no route reach `Runcobo::RouteNotFoundHandler`, which responds `404` with the body `404`. (Until an application declares a route of its own, a `GET /` gets the welcome page instead.) Pass a block for a custom response:

```crystal
not_found = Runcobo::RouteNotFoundHandler.new do |context|
  context.response.status_code = 404
  context.response.content_type = "application/json"
  context.response.print(%({"error":"route_not_found"})) unless context.request.method == "HEAD"
end
```

Put it last in the handler list.
