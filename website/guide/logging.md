---
description: Request IDs, access logs, and configuring log output and levels.
---

# Logging

Runcobo logs through Crystal's standard [`Log`](https://crystal-lang.org/api/Log.html) module under the source name `runcobo`.

## Access logs

`Runcobo::LogHandler`, first in the handler list that `cobo init` writes in `src/main.cr`, logs one line per request:

```text
INFO - runcobo: request_completed request_id=7c1f... method=GET path=/posts/1 status=200 elapsed_ms=0.412
```

- The **query string is not logged**, so tokens and personal data in URLs stay out of your logs.
- Failures are logged at `error` level with the exception attached, as `request_failed` or `unhandled_exception`.

## Database queries

With the store's query observer set to `Runcobo::QueryLog` — `cobo init` writes this in `src/main.cr` — the access log line also shows how many queries the request ran and how long they took in total:

```crystal [src/main.cr]
Blog::Store.open(ENV["DATABASE_URL"], observer: Runcobo::QueryLog.observer(Blog::Store)) do |store|
  Runcobo.start(handlers: [...] of HTTP::Handler)
end
```

```text
INFO - runcobo: request_completed request_id=7c1f... method=GET path=/posts status=200 elapsed_ms=3.912 queries=2 db_ms=1.204
```

A request that ran no query has no `queries=` field.

Each query is also logged at `debug` level under the `runcobo.query` source, by its name in `db/queries/` — never its SQL or arguments:

```text
DEBUG - runcobo.query: query name=GetPost elapsed_ms=0.402 -- request_id: "7c1f..."
DEBUG - runcobo.query: query_failed name=CreatePost elapsed_ms=1.113 error=PQ::PQError -- request_id: "7c1f..."
```

To see them in development, call `Log.setup_from_env` in `src/main.cr` and add `LOG_LEVEL: DEBUG` to `development_environment` in [`runcobo.yml`](/cli/configuration), or bind only this source:

```crystal
Log.setup do |config|
  config.bind "*", :info, Log::IOBackend.new
  config.bind "runcobo.query", :debug, Log::IOBackend.new
end
```

### Repeated queries

When one request runs the same query 10 times or more, a warning names it — usually a lookup inside a loop. Replace it with one batch query ([Avoiding N+1 Queries](/guide/n-plus-one)):

```text
WARN - runcobo.query: repeated_query name=ListCommentsForPost count=25 method=GET path=/posts
```

Change the threshold with `Runcobo::QueryLog.repeat_threshold = 20`, or turn the warning off with `nil`.

Queries are counted for the fiber that handles the request. Queries run in a fiber you `spawn` are logged but not counted.

## Request IDs

When `LogHandler` is installed, every request gets an ID:

- If the client (or your load balancer) sends a non-empty `X-Request-Id` header, that value is used.
- Otherwise a random UUID is generated.

The ID is returned in the `X-Request-Id` response header, available as `request.request_id`, and attached to the log context — so logs you write while handling the request carry it automatically:

```crystal
module Posts
  Log = ::Log.for("posts")
end

class Posts::CreatePost < Blog::AdminAction
  post "/posts"

  call do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title, body: input.body)
    Posts::Log.info { "post_created id=#{post.id}" }   # carries request_id in its context
    render_json({id: post.id}, status_code: 201)
  end
end
```

### In spawned fibers and jobs

The ID lives in the log context of the fiber that handles the request, and `LogHandler` clears it when the request ends, so the next request on a kept-alive connection starts without it. A fiber you `spawn` starts with an empty context, and so does a background job, so pass the ID along:

```crystal
request_id = request.request_id
spawn do
  Log.with_context(request_id: request_id) do
    Posts::Log.info { "thumbnail_started id=#{post.id}" }
  end
end
```

```crystal
class Posts::NotifyAuthorJob < Blog::Job
  def perform(post_id : Int64, comment_id : Int64, request_id : String? = nil)
    Log.with_context(request_id: request_id) do
      # logs here carry the ID of the request that enqueued the job
    end
  end
end

Posts::NotifyAuthorJob.enqueue(tx, post_id: post.id, comment_id: comment.id, request_id: request.request_id)
```

## Configuring output

Use the standard `Log.setup` in `src/main.cr`, before starting the server. Pick one of these — a later `Log.setup` replaces an earlier one:

```crystal
Log.setup(:info)                              # info and above to STDOUT (the default)
```

```crystal
Log.setup(:debug, Log::IOBackend.new(STDERR)) # more detail, to STDERR
```

```crystal
Log.setup do |config|                         # a level per source
  config.bind "*", :warn, Log::IOBackend.new
  config.bind "runcobo", :info, Log::IOBackend.new
end
```

`Runcobo.logger(io, level: :info)` is a shortcut for `Log.setup(level, Log::IOBackend.new(io))`.

To control the level with the `LOG_LEVEL` environment variable instead (`DEBUG`, `INFO`, `WARN`, `ERROR`, `NONE`), call `Log.setup_from_env` before starting the server. Without it, `LOG_LEVEL` has no effect.

```crystal
Log.setup_from_env   # LOG_LEVEL=WARN hides the access log
```

## Turning access logs off

Leave `Runcobo::LogHandler` out of the handler list in `src/main.cr`. `SKIP_LOG=true` does the same, but only for the default handlers — when `Runcobo.start` is called without `handlers:`, as in a project without a database. With a database, `main.cr` passes its own list and `SKIP_LOG` has no effect. Either way, exceptions are still logged by `ErrorHandler`.

::: warning No LogHandler, no request IDs
`LogHandler` is also what assigns request IDs. Without it, `request.request_id` is `nil`, no `X-Request-Id` header is sent, and exception logs can't be correlated with requests. If you build your own handler list, keep `Runcobo::LogHandler` first.
:::
