---
description: Coming from Lucky? How actions, pipes, params, serializers, pages and Avram map to Runcobo.
---

# Coming from Lucky

Lucky and Runcobo share the core idea: **one class per action**, with its route declared inside it and as much as possible checked by the compiler. Pipes even have the same names. The main differences are how input is read, how responses are rendered and how the database is accessed.

## At a glance

| Lucky | Runcobo |
| --- | --- |
| `class Posts::Show < ApiAction` | `class Posts::ShowPost < Blog::BaseAction` |
| `get "/posts/:post_id" do ... end` | `get "/posts/:id"` + `call do ... end` |
| Route params as methods (`post_id`) | Contract fields: `validate(ShowPostContract).id` |
| `params.from_json`, operation params | One [contract](/guide/contracts) for path, query and body |
| `before require_sign_in` / `after` / `skip` | [`before` / `after` / `skip`](/guide/filters) — the same |
| A pipe returns `continue` | A filter that doesn't halt lets the request go on; `return byebye` halts |
| `json(...)`, serializers | `render_json(...)`, or [Jbuilder](/guide/views#jbuilder) templates |
| HTML pages and components | [Water](/guide/views#water) templates, layouts and partials |
| Avram models and query objects | Named SQL queries → a typed [`store`](/guide/database) |
| `SaveOperation` validations | Contracts for input; constraints in SQL for data |
| Avram migrations (Crystal DSL) | Plain SQL migrations |
| `lucky dev` | `bin/cobo dev` |
| `lucky routes` | `bin/cobo routes` |
| `lucky db.migrate` | `bin/cobo db migrate` |

## An action

```crystal
# Lucky
class Api::Posts::Show < ApiAction
  get "/api/posts/:post_id" do
    post = PostQuery.find(post_id)
    json PostSerializer.new(post)
  end
end
```

```crystal
# Runcobo
class Posts::ShowPost < Blog::BaseAction
  get "/posts/:id"

  call do
    input = validate(ShowPostContract)
    if post = store.get_post?(id: input.id)
      comments = store.list_comments_for_post(post_id: post.id)
      render                               # → show_post.jbuilder
    else
      not_found "post"                     # a 404, from Blog::BaseAction
    end
  end
end
```

```crystal [src/actions/posts/show_post_contract.cr]
class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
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

The path parameter is declared with a type in the contract, so `/posts/abc` is a `422` before your code runs, and the same contract also reads query and body fields.

## Pipes are filters

A Lucky pipe on a base action becomes a `before` filter on an abstract base action. The blog's admin actions inherit this one:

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

class Posts::CreatePost < Blog::AdminAction
  post "/posts"
  # ...
end
```

The behavior matches Lucky's pipes: filters run in declaration order, are inherited, and `skip authenticate` removes an inherited one. A filter that doesn't return `byebye` lets the request go on. See [Security](/guide/security#authenticate-before-reading-the-body) for why the check fails closed and compares in constant time.

## Avram becomes SQL

Instead of models and query objects, write each query in SQL and generate typed methods:

```sql [db/queries/posts.sql]
-- name: ListPosts :many
SELECT id, title, body, created_at FROM posts
ORDER BY id DESC
LIMIT sqlc.arg(row_limit) OFFSET sqlc.arg(row_offset)::bigint;
```

```crystal
store.list_posts(row_limit: 20, row_offset: 0)   # => Array(Blog::Store::ListPostsRow)
```

Both approaches are type-safe; Runcobo checks the SQL against your migrations when you run `bin/cobo generate`, and the result types come from the database schema. Related records are loaded explicitly, with a `JOIN` or [one batch query](/guide/n-plus-one).

## Pages become templates

Lucky renders HTML with page classes. Runcobo uses Water templates that sit beside the action, rendered with `render engine: :water` or by default after `Runcobo.views "src/actions", engine: :water`. See [Views](/guide/views).

## What's different

- **Input is a contract, not a method per param.** One `validate` call checks everything and returns a typed object.
- **Responses are templates or `render_json`.** There are no serializer classes.
- **SQL-first data access.** Runcobo uses [crsql](/guide/database) instead of an ORM: SQL is the source of truth, with no model classes like Avram's.
- **Smaller surface.** Runcobo has no asset pipeline, mailer or authentication generator. Bring the libraries you need.

Next: [Installation](/guide/installation), then the [complete blog example](/guide/example).
