---
description: Anatomy of a Runcobo action, the request lifecycle, and what's available inside call.
---

# Actions

An **action** handles one endpoint: a route, a name and a block. The actions of a business area are written together in one class, which inherits from your application's [`Blog::BaseAction`](/guide/project-structure#blog-baseaction) (which itself inherits from Runcobo's `BaseAction`).

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  patch "/posts/:id", :update_post, before: authenticate do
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

1. `Posts` is the area's class. It's `abstract` because it holds actions rather than being one.
2. `patch "/posts/:id"` declares the [route](/guide/routing), and `:update_post` names the action: this one is `Posts::UpdatePost`.
3. `before: authenticate` runs a [filter](/guide/filters) that checks the admin token, for this action only.
4. `validate(UpdatePostContract)` reads the path and body into typed input — see [Request Contracts](/guide/contracts).
5. `render` sends `update_post.jbuilder` — see [Views](/guide/views). `not_found` is a helper from `Blog::BaseAction`.

A new action instance is created for every request, so instance variables are request-scoped and never shared between requests.

## The name

The name gives the action its class, and everything else is found by it:

| In `Posts` | `:update_post` |
| --- | --- |
| Action, in logs, `cobo routes` and OpenAPI | `Posts::UpdatePost` |
| Contract | `Posts::UpdatePostContract`, written `UpdatePostContract` inside `Posts` |
| Template | `src/views/posts/update_post.jbuilder` |

Two actions of a class can't share a name; that's a compile error.

## The block

The block handles the request. Runcobo wraps it with filters, validation error handling and cleanup. It normally starts by reading its input with [`validate`](/guide/contracts) and ends by producing a response with one of the [render methods](/guide/responses). If it doesn't write anything, the client receives an empty `200 OK`.

`before` filters run before the block and `after` filters after it. A failed `validate` or an early `return` ends the block and skips the `after` filters — see [The request lifecycle](/guide/filters#the-request-lifecycle).

::: warning The block can't be empty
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

Your base action adds its own methods. The blog's defines `store`, its typed database queries (see [Dependencies](#dependencies)).

Prefer `validate` over reading `request.route_params` or `request.query_params` directly: the contract converts and checks the values.

## Options

An action takes [filters](/guide/filters) and a [rate limit](/guide/security#rate-limiting) of its own after its name:

```crystal
post "/posts", :create_post, before: authenticate, rate_limit: {to: 10, within: 1.minute} do
```

| Option | Takes |
| --- | --- |
| `before:`, `after:` | A method name, or several: `before: [authenticate, load_account]` |
| `skip:` | A filter of the class that this action doesn't run |
| `rate_limit:` | `{to:, within:}`, and optionally `by:` and `name:` |

Written at the top of the class, `before`, `after`, `rate_limit` and [`rescue_from`](/guide/errors#known-exceptions-rescue-from) apply to every action in it. They must come above the actions; below one, they'd miss it, so that's a compile error.

## Organizing actions

### Shared behavior in base classes

Put what every action needs into `Blog::BaseAction` — filters, helpers, access to dependencies. The blog's sets the reader's locale and gives every action `store` and a `not_found` helper ([see it](/guide/project-structure#blog-baseaction)). Actions call those helpers directly:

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

An area whose actions all need something extra declares it at the top of its class, such as `before authenticate` — see [Protecting actions](/guide/filters#protecting-actions). Several areas with the same needs can share an abstract class that inherits from `Blog::BaseAction`. Filters and [layouts](/guide/views#layouts) are inherited by subclasses.

Helpers several actions of an area need are private methods of its class; helpers used across areas go in `shared/`, and adapters for outside services in `integrations/` — see [Where everything else goes](/guide/project-structure#where-everything-else-goes).

### An action as a class

An action can also be a class of its own. Use this form when it needs several routes, helpers that only it uses, or a method such as [`max_request_body_size`](/guide/uploads#body-size-limit) overridden just for it:

```crystal [src/actions/posts/search_posts.cr]
class Posts::SearchPosts < Posts
  get "/search"
  post "/search"                       # for long queries sent as a form body
  rate_limit to: 30, within: 1.minute

  call do
    input = validate(SearchPostsContract)
    # ...
  end
end
```

`call do ... end` is the block; routes, filters and `rate_limit` are lines above it. `Posts::SearchPosts` inherits the filters and helpers of `Posts` here; inherit from `Blog::BaseAction` instead to leave them out. See [where to put the file](/guide/project-structure#an-action-in-a-file-of-its-own).

## Dependencies

Dependencies travel on the request context. The application's route handler puts them on each request's context, and the base action reads them back — the blog's `store` method returns `context.blog_store`. See [Dependency injection](/guide/server#dependency-injection) for the wiring.
