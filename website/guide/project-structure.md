---
description: How a Runcobo application is organized — business areas with actions, contracts and templates side by side.
---

# Project Structure

A Runcobo application is organized **by business area**. Each area is one flat folder under `src/actions/`, and every endpoint in it is three files with the same name: the action, its contract and its template. Everything else in `src/` is grouped by responsibility.

[`bin/cobo init`](/cli/#cobo-init) creates the skeleton of this layout for a new project; business areas are folders you add, and `support.cr`, `shared/` and `integrations/` come when you need them ([below](#where-everything-else-goes)). The examples throughout this guide come from the blog application in [`examples/blog`](https://github.com/runcobo/runcobo/tree/main/examples/blog):

```tree
blog/
  src/
    app.cr                       # Loads the application
    main.cr                      # Opens the store and starts the server
    seed.cr                      # Sample data for cobo db seed
    actions/
      base_action.cr             # Blog::BaseAction, the base of every action
      admin_action.cr            # Blog::AdminAction, for actions that need the admin token
      layouts/
        application.water        # The HTML layout
      home/
        show_home.cr             # Home::ShowHome
        show_home.water          # Its page
      posts/                     # One business area
        create_post.cr           # Posts::CreatePost
        create_post_contract.cr  # Its input
        create_post.jbuilder     # Its response
        show_post.cr
        show_post_contract.cr
        show_post.jbuilder
        ...
        partials/
          post.jbuilder          # Templates shared by this area's actions
      comments/
        create_comment.cr
        create_comment_contract.cr
        create_comment.jbuilder
        partials/
          comment.jbuilder
    web/                         # The request boundary
      handlers.cr                # Puts the store on each request
    persistence/
      generated/
        queries.cr               # Written by cobo generate
  db/
    migrations/                  # SQL migrations
    queries/                     # Named SQL queries, one file per table
      comments.sql
      posts.sql
  config/
    locales/                     # Translations: app.<language>.yml, rosetta.<language>.yml
  public/                        # Static files
  spec/
  AGENTS.md                      # Instructions for coding agents, written by cobo init
  runcobo.yml                    # Settings for cobo
  sqlc.yaml                      # Settings for code generation
  shard.yml
```

## One endpoint, three files

An endpoint's files sit next to each other and share a name:

```crystal [src/actions/posts/show_post_contract.cr]
class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
```

```crystal [src/actions/posts/show_post.cr]
class Posts::ShowPost < Blog::BaseAction
  get "/posts/:id"

  call do
    input = validate(ShowPostContract)   # path, query and body, checked together
    if post = store.get_post?(id: input.id)
      comments = store.list_comments_for_post(post_id: post.id)
      render   # → src/actions/posts/show_post.jbuilder
    else
      not_found "post"   # a helper in Blog::BaseAction, below
    end
  end
end
```

```crystal [src/actions/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

```crystal [src/actions/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

- **Names line up.** `Posts::ShowPost` lives in `posts/show_post.cr`, its contract is `Posts::ShowPostContract` in `show_post_contract.cr`, and `render` finds `show_post.jbuilder` beside it. Inside `Posts::ShowPost`, the contract can be written as just `ShowPostContract`.
- **Input is read with `validate`.** The first line of `call` validates the request against the action's contract and returns typed input — see [Request Contracts](/guide/contracts).
- **Qualified class names.** Write `class Posts::ShowPost`, not a `module Posts` wrapper in every file.
- **No per-endpoint folders.** An area stays flat. A contract's nested contracts are inner classes in the same contract file.
- **Shared code stays in the area.** Functions several actions in an area need go in its `support.cr`; shared templates go in its `partials/`.

Changing an endpoint means opening one folder, and everything about it — route, input, logic, response — is in front of you.

## Where everything else goes

| Folder | Holds |
| --- | --- |
| `actions/<area>/` | Actions, contracts, templates, `support.cr`, `partials/` |
| `web/` | The request boundary: route handlers, middleware, authentication |
| `persistence/` | Database access code you write; generated queries in `persistence/generated/` |
| `shared/` | Plain helpers used across areas |
| `integrations/` | Adapters for external services |

## `app.cr` and `main.cr`

`app.cr` loads the application in dependency order — the generated queries and the base action first, then everything that uses them:

```crystal [src/app.cr]
require "runcobo"
require "pg"
require "./persistence/generated/queries"

Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])

require "./actions/base_action"
require "./actions/admin_action"
require "./web/handlers"
require "./actions/**"
```

`Runcobo.i18n` declares the application's languages and loads `config/locales/` — see [Translations](/guide/i18n). `require "./actions/**"` loads every action **and** its contract — you never require a contract by hand. Within a folder, files load in alphabetical order, so `create_post.cr` comes before `create_post_contract.cr`. That's fine: the contract is only used inside `call`, and Crystal checks method bodies after every file is loaded. Templates aren't required at all; `render` compiles them in.

`main.cr` loads the app and starts the server:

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

Keep the two separate. Several tools load your routes and classes **without** starting a server:

| Tool | Loads |
| --- | --- |
| `cobo routes` | `src/app.cr`, to print the route table |
| `cobo console`, `cobo runner` | `src/app.cr`, before your code |
| Specs | `src/app.cr`, to dispatch requests in-process |
| `cobo dev` | `src/main.cr`, to run the server |

If `app.cr` started the server, each of these would block on `Runcobo.start`.

## One codebase, several services

Routes are collected at compile time, so a binary answers only the actions its entry file requires. Keep each part of the application in its own area folders and you can ship it as one service or several, without changing an action.

One binary for everything is `src/main.cr` as above. For a service with only some areas, give it its own app file and entry:

```crystal [src/services/billing_app.cr]
require "runcobo"
require "pg"
require "../persistence/generated/queries"
Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])
require "../actions/base_action"
require "../web/handlers"
require "../actions/invoices/**"
require "../actions/payments/**"
```

```crystal [src/services/billing.cr]
require "./billing_app"

Blog::Store.open(ENV["DATABASE_URL"]) do |store|
  Runcobo.start(handlers: [
    Runcobo::LogHandler.new,
    Runcobo::ErrorHandler.new,
    Blog::RouteHandler.new(store),
    Runcobo::RouteNotFoundHandler.new,
  ] of HTTP::Handler)
end
```

The services share the code in `persistence/`, `shared/` and `integrations/`. Where one area needs another's work, call a method in `shared/` rather than another area's action, so the call works the same in one binary and in several; when the other side runs elsewhere, that method is where an HTTP call to it goes. Deploy each service with its own deploy config ([Several services](/guide/deployment#several-services)).

## `Blog::BaseAction`

Every action inherits from one abstract base class, named after the application. It's the place for what all actions share — filters, helpers, and access to dependencies:

```crystal [src/actions/base_action.cr]
abstract class Blog::BaseAction < ::BaseAction
  before set_locale

  protected def store : Blog::Store::Queries
    context.blog_store
  end

  # Every request starts in the default locale; pick the reader's from the
  # Accept-Language header.
  private def set_locale
    I18n.locale = request.preferred_locale(I18n.available_locales, default: I18n.default_locale)
    context.response.headers["Content-Language"] = I18n.locale
    context.response.headers.add("Vary", "Accept-Language")
  end

  private def not_found(resource : String)
    render_json({error: "#{resource}_not_found"}, status_code: 404)
  end
end
```

`Blog::AdminAction` inherits from it and adds a `before` filter that checks the admin token, so the actions that change posts inherit from `Blog::AdminAction` instead — see [Filters](/guide/filters).

`store` reads the store from the request context, where `Blog::RouteHandler` in `src/web/handlers.cr` puts it for every request. [Dependency injection](/guide/server#dependency-injection) shows that wiring and why dependencies travel on the context; [Database Access](/guide/database#_4-give-actions-a-store) explains `Blog::Store`.

::: warning Require order
Crystal needs a class defined before another class inherits from it. `require "./actions/**"` loads a folder's own files alphabetically, so `admin_action.cr` would load before `base_action.cr` — and `Blog::AdminAction` inherits from `Blog::BaseAction`. That's why `app.cr` requires the base actions explicitly, in order, before `actions/**`.
:::

## Ignored files

```text [.gitignore]
/docs/
/lib/
/bin/
/.shards/
*.dwarf
/.local/                   # cobo's caches and SQLite databases
```

`crystal init` writes this `.gitignore`, and `cobo init` adds `/.local/`. `db/schema.snapshot.sql`, written by [`cobo db snapshot`](/cli/database#schema-snapshot), can be ignored or committed.

Commit `src/persistence/generated/` — it's generated, but it's part of your source.
