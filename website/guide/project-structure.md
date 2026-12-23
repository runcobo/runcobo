---
description: Where each file of a Runcobo application goes, how names connect them, and how the app is loaded.
---

# Project Structure

A Runcobo app is divided by **area**: posts, comments, accounts. An area has one file of actions, a folder of contracts and a folder of templates, all named after it.

```tree
src/
  actions/
    base_action.cr             # Blog::BaseAction, shared by every action
    posts.cr                   # Posts: all the endpoints about posts
  contracts/
    posts/
      create_post_contract.cr  # what POST /posts accepts
      show_post_contract.cr
  views/
    posts/
      create_post.jbuilder     # what POST /posts returns
      show_post.jbuilder
      partials/
        post.jbuilder          # shared by the area's templates
```

[`bin/cobo init`](/cli/#cobo-init) creates the folders. You add areas.

## How names connect files

`:show_post` in the class `Posts` defines the action `Posts::ShowPost`. Everything else is found from that:

| | In `Posts`, for `:show_post` |
| --- | --- |
| Contract | `ShowPostContract`, in `src/contracts/posts/show_post_contract.cr` |
| Template | `render` uses `src/views/posts/show_post.jbuilder` |
| In logs, `cobo routes` and OpenAPI | `Posts::ShowPost` |

- **Write one contract per file**, as `class Posts::ShowPostContract`. Don't wrap it in `module Posts`: `Posts` is a class. A contract nested in another stays in the same file.
- **Helpers several endpoints need** are private methods of the area's class.
- **Templates several endpoints need** go in the area's `partials/`.

To go from a URL to its code, run [`bin/cobo routes`](/cli/#cobo-routes).

## The whole project

This is the [example blog](https://github.com/runcobo/runcobo/tree/main/examples/blog), with the areas shortened:

```tree
blog/
  src/
    app.cr                 # Loads the application
    main.cr                # Opens the database and starts the server
    seed.cr                # Sample data
    actions/
    contracts/
    views/
      layouts/
        application.water  # The HTML layout
    web/
      handlers.cr          # Gives each request the database store
    persistence/
      generated/
        queries.cr         # Written by cobo generate. Commit it, don't edit it
  db/
    migrations/            # SQL migrations
    queries/               # Named SQL queries, one file per table
  config/
    locales/               # Translations and date formats
  public/                  # Static files
  spec/
  AGENTS.md                # Instructions for coding agents
  runcobo.yml              # Settings for cobo
  sqlc.yaml                # Settings for code generation
  shard.yml
```

As the app grows, these folders have a usual meaning. Create them when you need them:

| Folder | For |
| --- | --- |
| `src/actions/<area>/` | [Actions with a file of their own](#an-action-in-its-own-file) |
| `src/web/` | Route handlers and middleware |
| `src/persistence/` | Database code you write yourself, next to `generated/` |
| `src/shared/` | Helpers used by several areas |
| `src/integrations/` | Clients for outside services |
| `src/jobs/` | [Background jobs](/guide/jobs), set up by `cobo add queue` |

## An action in its own file

An endpoint with several routes, or a few helpers of its own, reads better as a class. Put it in a folder named after the area, and inherit from the area to get its filters and helpers:

```crystal [src/actions/posts/export_post.cr]
class Posts::ExportPost < Posts
  get "/posts/:id/export"
  head "/posts/:id/export"

  call do
    # ...
  end
end
```

Contracts, templates, `cobo routes` and OpenAPI work the same for both forms.

::: warning Keep `posts.cr` outside `posts/`
`src/actions/posts.cr` loads before the files in `src/actions/posts/`. If you move it inside, `export_post.cr` loads first and the build stops with `Posts is not a class, it's a module` or `undefined constant Posts`.
:::

## `app.cr` loads, `main.cr` starts

`src/app.cr` requires everything, in order: the generated queries, the base action, then the code that builds on them.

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

You rarely touch it. The last two lines pick up new files by themselves, and `render` compiles templates in without a `require`.

`src/main.cr` starts the server:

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

Keep them apart. Specs, `cobo routes`, `cobo openapi`, `cobo console` and `cobo runner` all load `app.cr` without starting a server. If it started one, each of them would hang.

::: tip Another base class
Crystal needs a class before anything can inherit from it, and `./actions/**` loads a folder alphabetically. If you add a second base class, require it by name next to `base_action`.
:::

## `Blog::BaseAction`

Every action inherits from one class named after your app. Put what all actions share there: filters, helpers, and access to the database.

```crystal [src/actions/base_action.cr]
abstract class Blog::BaseAction < ::BaseAction
  protected def store : Blog::Store::Queries
    context.blog_store
  end

  private def not_found(resource : String)
    render_json({error: "#{resource}_not_found"}, status_code: 404)
  end
end
```

`not_found` isn't part of Runcobo. The blog defines it, and the examples in this guide use it. `context.blog_store` is set for every request in `src/web/handlers.cr`; see [Dependencies](/guide/server#dependency-injection).

## What to commit

`crystal init` and `cobo init` write a `.gitignore` that covers `bin/`, `lib/` and `.local/`, where `cobo` keeps its caches and SQLite databases. Commit everything else, including `src/persistence/generated/` and `shard.lock`.
