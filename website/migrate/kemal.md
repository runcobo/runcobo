---
description: Coming from Kemal? How route blocks, env.params, filters, halt and handlers map to Runcobo's actions, contracts and filters.
---

# Coming from Kemal

Kemal and Runcobo are both Crystal frameworks built on `HTTP::Server` handlers, and both use [radix](https://github.com/luislavena/radix) for routing, so requests flow much the same way. The difference is structure: Kemal routes are blocks, while each Runcobo route is a class with a typed contract, its own filters and a compiled template. Runcobo also brings SQL-first data access and a CLI.

## At a glance

| Kemal | Runcobo |
| --- | --- |
| `get "/posts/:id" do \|env\| ... end` | `class Posts::ShowPost < Blog::BaseAction` with `get "/posts/:id"` and `call do ... end` |
| `env.params.url["id"]` | `validate(ShowPostContract).id` — already an `Int64` |
| `env.params.query["page"]` | A contract field, read from the query string |
| `env.params.json["name"].as(String)` | A contract field, read from the JSON body — typed, no casts |
| `before_all` / `before_get "/admin/*"` | `before` filters on a base action, such as `Blog::AdminAction` for the actions that need a token |
| `halt env, status_code: 401` | `render_json(..., status_code: 401)` then `return byebye` |
| `env.json(data)` | `render_json(data)` or a `.jbuilder` template |
| `render "src/views/post.ecr"` | `render` → a Water or Jbuilder template beside the action |
| `add_handler MyHandler.new` | The `handlers:` array of `Runcobo.start` ([Server](/guide/server#handlers)) |
| `Kemal.run` | `Runcobo.start` |
| `env.set` / `env.get` | Typed properties on the context ([dependency injection](/guide/server#dependency-injection)) |
| Your own database code | Generated, typed queries ([Database Access](/guide/database)) |
| Running with a file watcher | `bin/cobo dev` |

## A route block becomes an action

```crystal
# Kemal
get "/posts/:id" do |env|
  id = env.params.url["id"].to_i64?
  halt env, status_code: 422, response: "bad id" unless id
  post = DB_CONN.query_one?("SELECT id, title FROM posts WHERE id = $1", id, as: {Int64, String})
  if post
    env.response.content_type = "application/json"
    {id: post[0], title: post[1]}.to_json
  else
    halt env, status_code: 404, response: "not found"
  end
end
```

```crystal
# Runcobo
class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end

class Posts::ShowPost < Blog::BaseAction
  get "/posts/:id"

  call do
    input = validate(ShowPostContract)   # "abc" → a structured 422, automatically
    if post = store.get_post?(id: input.id)
      render_json({id: post.id, title: post.title})
    else
      not_found "post"                   # a 404, from Blog::BaseAction
    end
  end
end
```

In a project, the action, its contract and its template are three files in `src/actions/posts/` — see [Project Structure](/guide/project-structure).

## Reading input

Kemal gives you strings and `JSON::Any` from `env.params`, and you convert them. A Runcobo contract does the conversion and checking for the whole request at once:

```crystal
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
  end
end

call do
  input = validate(CreatePostContract)
  input.title   # String, stripped, 1 to 200 characters
  input.body    # String
end
```

Every problem is reported in one `422` response, with a code per field that clients can map to a form.

## Filters and halting

```crystal
# Kemal
require "crypto/subtle"

before_post "/posts" do |env|
  expected = ENV["BLOG_ADMIN_TOKEN"]?
  given = env.request.headers["Authorization"]?.try(&.lchop?("Bearer "))
  unless expected && !expected.empty? && given && Crypto::Subtle.constant_time_compare(given, expected)
    halt env, status_code: 401
  end
end
```

In Runcobo, the actions that need the check inherit it from an abstract base action. This is the blog's:

```crystal [src/actions/admin_action.cr]
require "crypto/subtle"

abstract class Blog::AdminAction < Blog::BaseAction
  before authenticate

  private def authenticate
    expected = ENV["BLOG_ADMIN_TOKEN"]?
    given = request.headers["Authorization"]?.try(&.lchop?("Bearer "))
    # Fail closed when no token is configured, and compare in constant time.
    unless expected && !expected.empty? && given && Crypto::Subtle.constant_time_compare(given, expected)
      render_json({error: "unauthorized"}, status_code: 401)
      return byebye
    end
  end
end
```

```crystal [src/actions/posts/create_post.cr]
class Posts::CreatePost < Blog::AdminAction
  post "/posts"
  # ...
end
```

Filters attach to classes, not path patterns, so an action's protection is visible in its declaration. Use [`skip`](/guide/filters#skipping-an-inherited-filter) to opt one action out. Request-wide behavior — CORS, compression — still belongs in an `HTTP::Handler`, as in Kemal. See [Security](/guide/security#authenticate-before-reading-the-body) for why the check fails closed and compares in constant time.

## Views

Kemal renders ECR files by path. Runcobo finds the template named after the action and compiles it in:

```crystal
class Posts::ShowPost < Blog::BaseAction
  get "/posts/:id"

  call do
    # ... load post and comments
    render   # → src/actions/posts/show_post.jbuilder
  end
end
```

Use [Jbuilder](/guide/views#jbuilder) for JSON and [Water](/guide/views#water) for HTML. Both can use the local variables of `call`.

## What you gain

- Typed input and uniform `422` errors without writing conversion code.
- One file per endpoint, with routes you can list: `bin/cobo routes`.
- SQL queries checked against your schema and generated as typed methods.
- Migrations, a dev server that rebuilds on save, a console and test databases from `bin/cobo`.
- Request IDs, structured logging, upload limits and graceful shutdown by default.

Next: [Installation](/guide/installation), then the [complete blog example](/guide/example).
