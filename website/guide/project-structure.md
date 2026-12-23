---
description: How a Runcobo application is organized — actions, contracts and templates, each grouped by business area.
---

# Project Structure

A Runcobo application keeps its actions, contracts and templates in three folders, each divided **by business area**. An area such as posts is one class of actions, `src/actions/posts.cr`, with its contracts in `src/contracts/posts/` and its templates in `src/views/posts/`. Everything else in `src/` is grouped by responsibility.

[`bin/cobo init`](/cli/#cobo-init) creates the skeleton of this layout for a new project; business areas are what you add, and `shared/`, `integrations/` and `jobs/` come when you need them ([below](#where-everything-else-goes)). The examples throughout this guide come from the blog application in [`examples/blog`](https://github.com/runcobo/runcobo/tree/main/examples/blog):

```tree
blog/
  src/
    app.cr                       # Loads the application
    main.cr                      # Opens the store and starts the server
    seed.cr                      # Sample data for cobo db seed
    actions/
      base_action.cr             # Blog::BaseAction, the base of every action
      posts.cr                   # Posts: the endpoints of one business area
      comments.cr
      home.cr
    contracts/
      posts/
        create_post_contract.cr  # The input of Posts::CreatePost
        show_post_contract.cr
        ...
      comments/
        create_comment_contract.cr
    views/
      layouts/
        application.water        # The HTML layout
      home/
        show_home.water          # The home page
      posts/
        create_post.jbuilder     # The response of Posts::CreatePost
        show_post.jbuilder
        ...
        partials/
          post.jbuilder          # Templates shared by this area's actions
      comments/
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

## An endpoint and its files

An area's endpoints are written in one class. Each has a name, and its contract and template are found by that name:

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)   # path, query and body, checked together
    if post = store.get_post?(id: input.id)
      comments = store.list_comments_for_post(post_id: post.id)
      render   # → src/views/posts/show_post.jbuilder
    else
      not_found "post"   # a helper in Blog::BaseAction, below
    end
  end

  # ... the area's other endpoints
end
```

```crystal [src/contracts/posts/show_post_contract.cr]
class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
```

```crystal [src/views/posts/show_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339
json.array!("comments", comments) do |json, comment|
  json.partial! "comments/partials/comment", comment: comment
end
```

```crystal [src/views/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

- **Names line up.** `:show_post` in `Posts` is the action `Posts::ShowPost`. Its contract is `Posts::ShowPostContract`, written as just `ShowPostContract` inside `Posts`, and `render` finds `posts/show_post.jbuilder`.
- **Input is read with `validate`.** The first line validates the request against the action's contract and returns typed input — see [Request Contracts](/guide/contracts).
- **One contract per file.** Write `class Posts::ShowPostContract`, not a `module Posts` wrapper. A contract's nested contracts are inner classes in the same file.
- **Shared code stays in the area.** Helpers several endpoints of an area need are private methods of its class; shared templates go in its `partials/`.

### An action in a file of its own

An endpoint that needs several routes, helpers of its own or a different body limit reads better as a class. Put it in a folder named after the area, and inherit from the area's class to get its filters and helpers:

```crystal [src/actions/posts/export_post.cr]
class Posts::ExportPost < Posts
  get "/posts/:id/export"
  head "/posts/:id/export"

  call do
    # ...
  end
end
```

Both forms define the same kind of action, so contracts, templates, `cobo routes` and OpenAPI work alike.

::: warning Keep the area's class outside that folder
`src/actions/posts.cr` loads before the files in `src/actions/posts/`. Inside the folder, a file such as `export_post.cr` would load first and the build would stop with `Posts is not a class, it's a module` or `undefined constant Posts`.
:::

## Where everything else goes

| Folder | Holds |
| --- | --- |
| `actions/` | One file per area, and `actions/<area>/` for actions in files of their own |
| `contracts/<area>/` | Request contracts |
| `views/<area>/` | Templates, with shared ones in `partials/`; layouts in `views/layouts/` |
| `web/` | The request boundary: route handlers, middleware, authentication |
| `persistence/` | Database access code you write; generated queries in `persistence/generated/` |
| `shared/` | Plain helpers used across areas |
| `integrations/` | Adapters for external services |
| `jobs/` | Background jobs and their base class, written by [`cobo add queue`](/cli/#cobo-add-queue) with `src/worker.cr` |

## `app.cr` and `main.cr`

`app.cr` loads the application in dependency order — the generated queries and the base action first, then everything that uses them:

```crystal [src/app.cr]
require "runcobo"
require "pg"
require "./persistence/generated/queries"

Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])

require "./actions/base_action"
require "./web/handlers"
require "./actions/**"
require "./contracts/**"
```

`Runcobo.i18n` declares the application's languages and loads `config/locales/` — see [Translations](/guide/i18n). `./actions/**` and `./contracts/**` load every action and contract — you never require one by hand. Actions come first, because `class Posts::ShowPostContract` needs `Posts` to be defined already. An action can still use its contract: Crystal checks the code inside an action after every file is loaded. Templates aren't required at all; `render` compiles them in.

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
| `cobo routes`, `cobo openapi` | `src/app.cr`, to print the route table or write the OpenAPI document |
| `cobo console`, `cobo runner` | `src/app.cr`, before your code |
| Specs | `src/app.cr`, to dispatch requests in-process |
| `cobo dev` | `src/main.cr`, to run the server |

If `app.cr` started the server, each of these would block on `Runcobo.start`.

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
    response.headers["Content-Language"] = I18n.locale
    response.headers.add("Vary", "Accept-Language")
  end

  # For actions that change posts: `before: authenticate`.
  private def authenticate
    # ... answers 401 without the admin token
  end

  private def not_found(resource : String)
    render_json({error: "#{resource}_not_found"}, status_code: 404)
  end
end
```

`set_locale` runs for every action. `authenticate` runs only for the actions that ask for it, such as `post "/posts", :create_post, before: authenticate do` — see [Filters](/guide/filters).

`store` reads the store from the request context, where `Blog::RouteHandler` in `src/web/handlers.cr` puts it for every request. [Dependency injection](/guide/server#dependency-injection) shows that wiring and why dependencies travel on the context; [Database Access](/guide/database#_4-give-actions-a-store) explains `Blog::Store`.

::: warning Require order
Crystal needs a class defined before another class inherits from it. `require "./actions/**"` loads a folder's own files alphabetically, so an area that sorts before `base_action.cr`, such as `accounts.cr`, would load before `Blog::BaseAction` exists. That's why `app.cr` requires `base_action` explicitly, before `actions/**`. Do the same with any other base class you add.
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
