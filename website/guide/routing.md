---
description: Declare routes, read path parameters with their types, and list every route in the app.
---

# Routing

A route is the first line of its action. There is no separate routes file.

```crystal
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    # ...
  end

  post "/posts", :create_post do
    # ...
  end
end
```

Use `get`, `post`, `put`, `patch`, `delete`, `options` or `head`, or `ws` for a [WebSocket](/guide/realtime#websockets). Each takes a path that starts with `/`, then the action's name.

## Path parameters

A `:name` in the path matches one segment. List it in the contract to get it with its type:

```crystal [src/actions/users.cr]
abstract class Users < Blog::BaseAction
  get "/orgs/:org/users/:id", :show_user do
    input = validate(ShowUserContract)
    render_json({org: input.org, id: input.id})   # id is an Int64
  end
end
```

```crystal [src/contracts/users/show_user_contract.cr]
class Users::ShowUserContract < RequestValidation::Contract
  schema do
    required :org, String
    required :id, Int64, gt: 0
  end
end
```

`GET /orgs/acme/users/abc` gets a `422`, and the action never sees it.

Values are decoded for you, once: `/users/%E5%BC%A0%E4%B8%89` gives `张三`. An encoded slash stays inside its parameter, so `a%2Fb` gives `a/b`. A `+` in a path stays a `+`.

The raw strings are in `request.route_params`, but a contract is safer: it checks the value and documents it.

## How a request is matched

- By method and path. The query string plays no part.
- With or without a trailing slash: `/posts/` finds `/posts`.
- If nothing matches, the client gets a [`404`](/guide/errors#no-matching-route).

::: warning `get` doesn't answer `HEAD`
If you need `HEAD`, declare it with `head` and [decide what to send](/guide/responses#head-and-conditional-requests).
:::

## Several routes for one action

Write the action [as a class](/guide/actions#an-action-as-a-class), with a line for each route:

```crystal
class Posts::SearchPosts < Posts
  get "/search"
  post "/search"

  call do
    # ...
  end
end
```

## Other HTTP methods

In a class, `route` takes any method:

```crystal
class Cache::PurgeCache < Blog::BaseAction
  route "PURGE", "/cache/:key"

  call do
    render_empty status_code: 204
  end
end
```

## List the routes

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

`GET /healthcheck` is built in. It returns the current time as text without touching the database, for load balancers and containers.
