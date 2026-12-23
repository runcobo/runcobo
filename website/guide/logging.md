---
description: Read the access log, find a request's queries, follow one request by its ID, and choose what gets logged.
---

# Logging

Each request writes one line:

```text
INFO - runcobo: request_completed request_id=7c1f... method=GET path=/posts status=200 elapsed_ms=3.912 queries=2 db_ms=1.204
```

It says how long the request took, how many database queries it ran and how long they took. The query string is left out, so tokens and personal data in addresses stay out of your log.

Unhandled exceptions are logged as errors, with their backtrace. Those you [map to a response](/guide/errors#map-an-exception-to-a-response) are logged at `debug`.

## Follow a request

Every request has an ID. It's in each log line, in `request.request_id`, and in the `X-Request-Id` header of the response, so a visitor can quote it. If your load balancer sends an `X-Request-Id`, that one is used.

Lines you log while handling a request carry it too:

```crystal
module Posts
  Log = ::Log.for("posts")
end
```

```crystal
Posts::Log.info { "post_created id=#{post.id}" }
```

[Background jobs](/guide/jobs#the-request-s-id-and-locale) keep the ID of the request that started them. A fiber you `spawn` doesn't, so pass it along:

```crystal
request_id = request.request_id
spawn do
  Log.with_context(request_id: request_id) do
    Posts::Log.info { "thumbnail_started id=#{post.id}" }
  end
end
```

## Database queries

At `debug` level, each query has a line with its name in `db/queries/`, never its SQL or values:

```text
DEBUG - runcobo.query: query name=GetPost elapsed_ms=0.402 -- request_id: "7c1f..."
```

When one request runs the same query 10 times or more, a warning tells you. It usually means a [query inside a loop](/guide/n-plus-one):

```text
WARN - runcobo.query: repeated_query name=ListCommentsForPost count=25 method=GET path=/posts
```

Change the number with `Runcobo::QueryLog.repeat_threshold = 20`, or set it to `nil` for no warning.

This works because `cobo init` passes `observer: Runcobo::QueryLog.observer(Blog::Store)` when it opens the store. Queries in a fiber you `spawn` are logged but not counted.

## Choose what's logged

Runcobo uses Crystal's [`Log`](https://crystal-lang.org/api/Log.html), and logs `info` and above to standard output. To set the level from outside, add this to `src/main.cr` before the server starts:

```crystal
Log.setup_from_env
```

Then `LOG_LEVEL=DEBUG` shows every query and `LOG_LEVEL=WARN` hides the access log. For development, put it in [`runcobo.yml`](/cli/configuration#development-server). Without that line, `LOG_LEVEL` does nothing.

For a level per source, set it up in code instead:

```crystal
Log.setup do |config|
  config.bind "*", :info, Log::IOBackend.new
  config.bind "runcobo.query", :debug, Log::IOBackend.new
end
```

Only the last `Log.setup` counts.

## Turn off the access log

Prefer `LOG_LEVEL=WARN`. If you remove `Runcobo::LogHandler` from the handlers in `src/main.cr`, requests also lose their IDs.

In an app that calls `Runcobo.start` without `handlers:`, `SKIP_LOG=true` removes it for you.
