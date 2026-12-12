# AGENTS.md

This is a [Runcobo](https://runcobo.github.io/runcobo/) application, written in Crystal. Follow this file and the guide, not habits from Rails or other Crystal frameworks.

## Commands

- `bin/cobo dev` runs the server and restarts it on changes
- `bin/cobo test` runs the specs; add `--prepare` after a new migration
- `bin/cobo generate` regenerates query code after changing `db/`
- `crystal tool format` before committing

## Actions

An endpoint is an action and its contract, side by side in `src/actions/<area>/`. Examples use `Blog`; use this project's module from `src/actions/base_action.cr`.

```crystal
# src/actions/posts/show_post_contract.cr
class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end

# src/actions/posts/show_post.cr
class Posts::ShowPost < Blog::BaseAction
  get "/posts/:id"

  call do
    input = validate(ShowPostContract)
    render_json({id: input.id})
  end
end
```

- Read input only with `validate(Contract)`; there is no `params`.
- Filters are `before name` and `after name`. To stop a request, a `before` filter renders a response and returns `byebye`.
- Put temporary files in `.local/`.

## Templates

`render` renders the `.jbuilder` file beside the action. It's Crystal Jbuilder, not Rails Jbuilder:

```crystal
# src/actions/posts/list_posts.jbuilder — uses the local `posts` from `call`, not `@posts`
json.array!("posts", posts) do |json, post|
  json.partial! "posts/partials/post", post: post
end

# src/actions/posts/partials/post.jbuilder — the first line declares its locals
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
