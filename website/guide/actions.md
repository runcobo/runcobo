---
description: Anatomy of a Runcobo action, the request lifecycle, and what's available inside call.
---

# Actions

An **action** handles one endpoint. It's a class that inherits from your application's [`Blog::BaseAction`](/guide/project-structure#blog-baseaction) (which itself inherits from Runcobo's `BaseAction`), or from an abstract subclass of it, declares its routes, and implements `call`.

```crystal [src/actions/posts/update_post.cr]
class Posts::UpdatePost < Blog::AdminAction
  patch "/posts/:id"

  call do
    input = validate(UpdatePostContract)
    post = store.update_post?(id: input.id,
      title: input.title.try(&.strip), title_present: input.title_present?,
      body: input.body, body_present: input.body_present?)
    if post
      render
    else
      not_found "post"
    end
  end
end
```

Reading it top to bottom:

1. `Blog::AdminAction` is the parent class. Its `before` [filter](/guide/filters) checks the admin token, so this action only runs for the admin.
2. `patch "/posts/:id"` declares the [route](/guide/routing).
3. `call do ... end` is the handler.
4. `validate(UpdatePostContract)` reads the path and body into typed input — see [Request Contracts](/guide/contracts).
5. `render` sends `update_post.jbuilder` — see [Views](/guide/views). `not_found` is a helper from `Blog::BaseAction`.

A new action instance is created for every request, so instance variables are request-scoped and never shared between requests.

## The `call` block

`call do ... end` defines the action's handler. Write it as a block, not as `def call` — the macro wraps your code with filters, validation error handling and cleanup.

The block normally starts by reading its input with [`validate`](/guide/contracts) and ends by producing a response with one of the [render methods](/guide/responses). If it doesn't write anything, the client receives an empty `200 OK`.

`before` filters run before the block and `after` filters after it. A failed `validate` or an early `return` ends the block and skips the `after` filters — see [The request lifecycle](/guide/filters#the-request-lifecycle).

::: warning A `call` block can't be empty
A block containing only comments doesn't compile. Put at least one expression in it, even while sketching.
:::

## What's available inside an action

| Method | Description |
| --- | --- |
| `validate(Contract)` | Check the request against a contract and return typed input (see [Request Contracts](/guide/contracts)) |
| `render`, `render_json`, `redirect`, ... | Send the response (see [Responses](/guide/responses)) |
| `byebye` | Halt the request from a filter (see [Filters](/guide/filters#halting-a-request)) |
| `request` | The `HTTP::Request` |
| `response` | The `HTTP::Server::Response` — set headers here, such as `response.headers["ETag"] = etag`, then render as usual |
| `context` | The `HTTP::Server::Context`, which carries the dependencies set by your route handler |
| `session`, `cookies` | The visitor's encrypted session and the request's cookies (see [Cookies & Sessions](/guide/cookies)) |
| `h(value)` | Escape a value for HTML in an ECR template (see [Views](/guide/views#ecr)) |
| `request.route_params` | Raw, percent-decoded path parameters as `Hash(String, String)` |
| `raw_body` | The request body as a `String`, read on first use (`nil` for multipart bodies — see [Uploads](/guide/uploads#reading-the-raw-body)) |
| `upload(name)`, `uploads(name)` | Uploaded files (see [Uploads](/guide/uploads)) |
| `request.remote_ip`, `request.base_url`, `request.url`, ... | Client and host information (see [Proxies](/guide/proxies)) |
| `request.request_id` | The request ID, also sent as `X-Request-Id` |

At class level, next to the route, an action can also declare [filters](/guide/filters), a [`rate_limit`](/guide/security#rate-limiting) and [`rescue_from`](/guide/errors#known-exceptions-rescue-from) handlers; all three are inherited by subclasses.

Your base action adds its own methods. The blog's defines `store`, its typed database queries (see [Dependencies](#dependencies)).

Prefer `validate` over reading `request.route_params` or `request.query_params` directly: the contract converts and checks the values.

## Organizing actions

### Shared behavior in base classes

Put what every action needs into `Blog::BaseAction` — filters, helpers, access to dependencies. The blog's sets the reader's locale and gives every action `store` and a `not_found` helper ([see it](/guide/project-structure#blog-baseaction)). Actions call those helpers directly:

```crystal [src/actions/posts/show_post.cr]
class Posts::ShowPost < Blog::BaseAction
  get "/posts/:id"

  call do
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

For a group of actions with extra needs, add an abstract class that inherits from `Blog::BaseAction`. The blog's write endpoints, such as `Posts::UpdatePost` above, inherit from `Blog::AdminAction`, which requires the admin token — see [Protecting a group of actions](/guide/filters#protecting-a-group-of-actions). Filters and [layouts](/guide/views#layouts) are inherited by subclasses.

### One endpoint per class

Keep each action focused on one endpoint, and share code through plain methods rather than deep action inheritance chains. Functions several actions in an area need go in that area's `support.cr`; helpers used across areas go in `shared/`, and adapters for outside services in `integrations/` — see [Where everything else goes](/guide/project-structure#where-everything-else-goes).

## Dependencies

Dependencies travel on the request context. The application's route handler puts them on each request's context, and the base action reads them back — the blog's `store` method returns `context.blog_store`. See [Dependency injection](/guide/server#dependency-injection) for the wiring.
