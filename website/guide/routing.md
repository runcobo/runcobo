---
description: Declare routes on actions, capture typed path parameters, and inspect the route table.
---

# Routing

Each action starts with its route. There is no central routes file.

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)
    if post = store.get_post?(id: input.id)
      comments = store.list_comments_for_post(post_id: post.id)
      render
    else
      not_found "post"
    end
  end
end
```

## HTTP methods

Use the method named after the HTTP method, then the path and the action's [name](/guide/actions#the-name):

| Declaration | Method |
| --- | --- |
| `get "/path", :name do` | `GET` |
| `post "/path", :name do` | `POST` |
| `put "/path", :name do` | `PUT` |
| `patch "/path", :name do` | `PATCH` |
| `delete "/path", :name do` | `DELETE` |
| `options "/path", :name do` | `OPTIONS` |
| `head "/path", :name do` | `HEAD` |
| `ws "/path", :name do` | A WebSocket handshake (a `GET` asking to upgrade) — see [Real-time](/guide/realtime#websockets) |

For anything else — `LINK`, `PURGE`, WebDAV methods — write the action [as a class](/guide/actions#an-action-as-a-class) and use `route`:

```crystal
class Cache::PurgeCache < Blog::BaseAction
  route "PURGE", "/cache/:key"

  call do
    render_empty status_code: 204
  end
end
```

Every path must start with `/`.

::: warning HEAD is not automatic
A `get` route does not answer `HEAD` requests. If you need `HEAD`, declare it explicitly with `head` and decide what to send — see [Empty responses](/guide/responses#empty-responses).
:::

## Several routes, one action

An action written [as a class](/guide/actions#an-action-as-a-class) can register any number of routes. This is handy for aliases or for serving the same handler on two methods:

```crystal
class Posts::SearchPosts < Blog::BaseAction
  get "/search"
  post "/search"   # for long queries sent as a form body

  call do
    # ...
  end
end
```

## Path parameters

Name a segment with `:name`, and list it in the action's contract to receive it typed:

```crystal [src/contracts/users/show_user_contract.cr]
class Users::ShowUserContract < RequestValidation::Contract
  schema do
    required :org, String
    required :id, Int64, gt: 0
  end
end
```

```crystal [src/actions/users.cr]
abstract class Users < Blog::BaseAction
  get "/orgs/:org/users/:id", :show_user do
    input = validate(ShowUserContract)
    render_json({org: input.org, id: input.id})   # input.id is an Int64
  end
end
```

`GET /orgs/acme/users/abc` is rejected with a `422` and an `invalid_type` error on `["id"]` — the rest of the action never runs.

### Decoding

Routes are matched against the **raw** request path, and each parameter value is percent-decoded afterwards:

| Request path | `:id` value |
| --- | --- |
| `/users/42` | `42` |
| `/users/%E5%BC%A0%E4%B8%89` | `张三` |
| `/users/a%2Fb` | `a/b` — an encoded slash stays inside the parameter |
| `/users/a+b` | `a+b` — `+` is not a space in paths |

Don't decode parameters again in your code.

### Untyped access

Path parameters are also available as strings in `request.route_params` (a `Hash(String, String)`). Prefer listing them in the contract — it documents the parameter and validates it.

## Matching rules

- A request matches on **method and path**. The query string is ignored for matching.
- A trailing slash is tolerated: `/posts/` matches a route declared as `/posts`.
- Unmatched requests fall through to the next handler — by default a plain `404` (see [Error Handling](/guide/errors#not-found)).

## Built-in route

Runcobo registers `GET /healthcheck`, which returns the current UTC time as plain text. Use it for load balancer and container health checks.

## Listing routes

The [`cobo routes`](/cli/#cobo-routes) command compiles your application entry and prints every registered route:

```sh
bin/cobo routes
```

```text
Routes
╭────────┬──────────────┬──────────────────────╮
│ METHOD │ PATH         │ ACTION               │
├────────┼──────────────┼──────────────────────┤
│ GET    │ /healthcheck │ Runcobo::Healthcheck │
│ POST   │ /posts       │ Posts::CreatePost    │
│ GET    │ /posts/:id   │ Posts::ShowPost      │
╰────────┴──────────────┴──────────────────────╯
3 routes
```
