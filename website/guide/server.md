---
description: Configure the server, add middleware, hand dependencies to actions, and shut down cleanly.
---

# Server & Middleware

`src/main.cr` starts the server with a list of handlers. This is the one `cobo init` writes:

```crystal [src/main.cr]
require "./app"

Blog::Store.open(ENV["DATABASE_URL"], observer: Runcobo::QueryLog.observer(Blog::Store)) do |store|
  Runcobo.start(handlers: [
    Runcobo::LogHandler.new,
    Runcobo::ErrorHandler.new,
    Blog::RouteHandler.new(store),
    Runcobo::RouteNotFoundHandler.new,
  ] of HTTP::Handler)
end
```

Without a database, it's just `Runcobo.start`, which uses the same list with `Runcobo::RouteHandler`.

## Options

| Argument | Environment variable | Default |
| --- | --- | --- |
| `host:` | `HOST` | `0.0.0.0` |
| `port:` | `PORT` | `3000` |
| `cert:`, `key:` | `CERT`, `KEY` | none. Set both to serve HTTPS |
| `reuse_port:` | `REUSE_PORT` | `false` |
| `shutdown_timeout:` | | `30.seconds` |
| `proxy_config:` | | [trusts no proxy](/guide/proxies) |
| `handlers:` | | the list above |

An argument wins over the variable.

**Use every CPU core.** One process uses one core. Start one per core, each with `REUSE_PORT=true`, and the operating system spreads connections between them.

## Handlers

A request goes through the handlers in order. Each one answers, or passes it on:

<Flow>
  <FlowStep title="Log" code="LogHandler" note="Gives the request an ID and logs it." />
  <FlowStep title="Catch errors" code="ErrorHandler" note="Turns exceptions into a 500." />
  <FlowStep title="Route" code="RouteHandler" note="Runs the matching action. Serves /docs if OpenAPI is on." />
  <FlowStep title="Not found" code="RouteNotFoundHandler" note="Answers 404 for the rest." />
</Flow>

Add to the list what you need. Order matters: a handler sees only what the ones before it pass on.

```crystal
Runcobo.start(handlers: [
  Runcobo::LogHandler.new,
  Runcobo::CORSHandler.new(origins: ["https://app.example.com"]),
  Runcobo::ErrorHandler.new,
  HTTP::CompressHandler.new,                                 # from Crystal itself
  Runcobo::StaticFiles.new("/assets", directory: "public"),
  Blog::RouteHandler.new(store),
  Runcobo::RouteNotFoundHandler.new,
] of HTTP::Handler)
```

See [CORS](/guide/security#cors) and [Static Files](/guide/static-files).

### Write a handler

Include `HTTP::Handler`, and call `call_next` to pass the request on:

```crystal
class MaintenanceHandler
  include HTTP::Handler

  def call(context)
    if ENV["MAINTENANCE"]? == "true"
      context.response.status_code = 503
      context.response.print "Down for maintenance"
      return
    end
    call_next(context)
  end
end
```

Handlers are for things that concern every request. For some actions only, use a [filter](/guide/filters).

## Dependency injection

Actions get the database, settings and clients for other services from the request's **context**. You create each one once in `main.cr`, and nothing is global. Here's how to add settings next to the store.

**1. Declare it on the context, and set it for each request:**

```crystal [src/web/handlers.cr]
record Blog::Settings, public_base_url : String

class HTTP::Server::Context
  property! blog_store : Blog::Store::Queries
  property! blog_settings : Blog::Settings
end

module Blog
  class RouteHandler < Runcobo::RouteHandler
    def initialize(@store : Store::Queries, @settings : Settings)
    end

    protected def build_action(action_class : Runcobo::Action.class, context : HTTP::Server::Context) : Runcobo::Action
      context.blog_store = @store
      context.blog_settings = @settings
      super
    end
  end
end
```

**2. Give actions a short name for it:**

```crystal [src/actions/base_action.cr]
protected def settings : Blog::Settings
  context.blog_settings
end
```

**3. Create it in `main.cr`, and pass it in:**

```crystal [src/main.cr]
settings = Blog::Settings.new(public_base_url: ENV["PUBLIC_BASE_URL"])
# ...
    Blog::RouteHandler.new(store, settings),
```

Specs build the same `RouteHandler` with their own values.

## Environment

`RUNCOBO_ENV` says where the app runs. `cobo` sets it for you on your machine. **In production, set it yourself**: when it's missing, the app thinks it's in development, and warns about it at startup.

```crystal
Runcobo.env           # "development", "test", "staging" or "production"
Runcobo.production?   # also development?, test?, staging?
Runcobo.local?        # development or test
```

To switch something off outside real deployments, ask `local?`. Asking `production?` would switch it off on staging too:

```crystal
send_emails = !Runcobo.local?
```

The [deploy scripts](/guide/deployment) set `production`. Runcobo itself uses it for one thing: the welcome page appears only in development.

## Shutting down

On `SIGTERM` or `SIGINT`, the server stops accepting connections, answers new requests on open ones with a `503`, and waits up to `shutdown_timeout` for the rest to finish. [Event streams and WebSockets](/guide/realtime#shutdown) are asked to close first, so they don't hold it up.

## Without `Runcobo.start`

Build the server yourself to do something unusual, such as let the system choose a free port:

```crystal
server = Runcobo::Server.new(handlers: handlers, proxy_config: proxy_config)
server.port = 0
server.listen     # blocks; server.port is now the port it got
```
