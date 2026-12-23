# AGENTS.md

This is a [Runcobo](https://runcobo.github.io/runcobo/) application, written in Crystal. Follow this file and the guide, not habits from Rails or other Crystal frameworks.

## Commands

- `bin/cobo dev` runs the server and restarts it on changes
- `bin/cobo test` runs the specs; add `--prepare` after a new migration
- `bin/cobo generate` regenerates query code after changing `db/`
- `crystal tool format` before committing

## Actions

One class per area holds its endpoints: `src/actions/posts.cr`. Contracts go in `src/contracts/<area>/`, one per file, and templates in `src/views/<area>/`. Examples use `Blog`; use this project's module from `src/actions/base_action.cr`.

```crystal
# src/actions/posts.cr
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)
    render_json({id: input.id})
  end
end

# src/contracts/posts/show_post_contract.cr
class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
```

- The name gives the rest: `:show_post` is the action `Posts::ShowPost`, with the contract `Posts::ShowPostContract` and the template `src/views/posts/show_post.jbuilder`.
- Read input only with `validate(Contract)`; there is no `params`.
- Filters: `before name` and `after name` above the endpoints run for all of them; `before: name`, `after: name` and `skip: name` on one endpoint only for it: `post "/posts", :create_post, before: authenticate do`. To stop a request, a `before` filter renders a response and returns `byebye`.
- `rate_limit: {to: 10, within: 1.minute}` on an endpoint runs before its own filters but after the class's, so requests a class-level `before authenticate` refuses aren't counted.
- An endpoint that needs its own helpers or several routes can be a class in its own file: `class Posts::ExportPost < Posts` in `src/actions/posts/export_post.cr`, with `get "/posts/export"` and `call do ... end`.
- Put temporary files in `.local/`.

## Templates

`render` renders the `.jbuilder` file named after the endpoint. It's Crystal Jbuilder, not Rails Jbuilder:

```crystal
# src/views/posts/list_posts.jbuilder — uses the local `posts` from the endpoint, not `@posts`
json.array!("posts", posts) do |json, post|
  json.partial! "posts/partials/post", post: post
end

# src/views/posts/partials/post.jbuilder — the first line declares its locals
# locals: post
json.id post.id
```

## Translations

- Translate with full keys from `config/locales/app.<locale>.yml`: `I18n.t("posts.title")`, `I18n.t("posts.comments", count: n)` for plurals, named arguments for `%{name}`. Keys, locales and arguments are checked at compile time.
- Format with `I18n.l_date(time, :short)`, `I18n.l_time`, `I18n.l_number`.
- Locales are declared once with `Runcobo.i18n(...)` in `src/app.cr`. Every request starts in the default locale; to choose another, set it in a `before` filter: `I18n.locale = request.preferred_locale(I18n.available_locales, default: I18n.default_locale)`.
- Use only `I18n`: no relative keys, no Rosetta `r(...)` or `@[Rosetta::...]` annotations.

## Database

- Migrations are new SQL files in `db/migrations/`; never edit a committed one.
- Queries are named SQL in `db/queries/` (`-- name: GetPost :one`). Run `bin/cobo generate`, then call them on `store`.
- Never edit `src/persistence/generated/`.

Guide: https://runcobo.github.io/runcobo/guide/introduction
