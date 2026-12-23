---
description: Write endpoints as actions — a route, a name and a block — and share code between them.
---

# Actions

An **action** handles one endpoint. You write it as a route, a name and a block, inside the class of its [area](/guide/project-structure):

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    input = validate(ShowPostContract)
    if post = store.get_post?(id: input.id)
      render
    else
      not_found "post"
    end
  end
end
```

Most actions have the same three parts: read the input with [`validate`](/guide/contracts), do the work, and send a response with [`render`](/guide/views) or one of the [other render methods](/guide/responses).

The class is `abstract` because it holds actions and isn't one itself. The name must be unique in its class, and [leads to the contract and the template](/guide/project-structure#how-names-connect-files).

## What you can use in the block

| | |
| --- | --- |
| `validate(Contract)` | Typed input from the path, query and body. [Contracts](/guide/contracts) |
| `render`, `render_json`, `redirect`, ... | Send the response. [Responses](/guide/responses) |
| `request`, `response` | The `HTTP::Request` and `HTTP::Server::Response` |
| `response.headers["ETag"] = etag` | Set a header, before you render |
| `session`, `cookies` | [Cookies & Sessions](/guide/cookies) |
| `upload(name)`, `uploads(name)` | [Uploaded files](/guide/uploads) |
| `raw_body` | The body as a `String`, or `nil` for a multipart form |
| `request.remote_ip`, `request.url` | [Client and address](/guide/proxies), correct behind a proxy |
| `request.request_id` | The ID in your logs, also sent as `X-Request-Id` |
| `context` | The `HTTP::Server::Context`, which carries your [dependencies](/guide/server#dependency-injection) |
| `h(value)` | Escape a value for HTML in an [ECR template](/guide/views#ecr) |

Your base action adds to these. In the blog, that's `store`, the database.

Every request gets a new object, so instance variables never leak from one request to the next.

::: details What if the block sends nothing?
The client gets an empty `200 OK`. A block with only comments in it doesn't compile, so put something there, even while sketching.
:::

## Options

Filters and a rate limit for one action go after its name:

```crystal
post "/posts", :create_post, before: authenticate, rate_limit: {to: 10, within: 1.minute} do
```

| Option | Takes |
| --- | --- |
| `before:`, `after:` | A method to run before or after, or several: `[authenticate, load_account]` |
| `skip:` | A filter of the class that this action doesn't need |
| `rate_limit:` | `{to:, within:}`, with optional `by:` and `name:` |

[Filters](/guide/filters) explains them, and the order they run in.

## Share code between actions

- **For one area,** write private methods in its class. A `before authenticate` line at the top of the class runs for every action in it.
- **For every action,** add to [`Blog::BaseAction`](/guide/project-structure#blog-baseaction).
- **For some areas,** such as everything an admin sees, write an abstract class between the two and inherit from it.

Lines such as `before`, `after`, `rate_limit` and [`rescue_from`](/guide/errors#map-an-exception-to-a-response) at the top of a class must come above its actions. Below one, they'd miss it, so that's a compile error.

## An action as a class

The block form covers most endpoints. Write a class instead when an action needs

- several routes,
- helpers that only it uses, or
- a method overridden just for it, such as [`max_request_body_size`](/guide/uploads#change-the-size-limit).

```crystal [src/actions/posts/search_posts.cr]
class Posts::SearchPosts < Posts
  get "/search"
  post "/search"                       # for long queries sent as a form
  rate_limit to: 30, within: 1.minute

  call do
    input = validate(SearchPostsContract)
    # ...
  end
end
```

`call do` is the block. Routes, filters and limits are lines above it. This class inherits what `Posts` declares; inherit from `Blog::BaseAction` to leave that out. [Where the file goes](/guide/project-structure#an-action-in-its-own-file).
