---
description: Run code around an action with before and after filters; halt requests early; protect a group of actions; skip inherited filters.
---

# Filters

Filters are methods that run around an action's `call` block. Declare them by name:

```crystal
class Pages::ShowPage < Blog::BaseAction
  get "/pages/:slug"

  before set_cache_headers
  after record_view

  call do
    input = validate(ShowPageContract)
    if page = store.get_page?(slug: input.slug)
      render_json({slug: page.slug, title: page.title})
    else
      not_found "page"
    end
  end

  private def set_cache_headers
    response.headers["Cache-Control"] = "public, max-age=60"
  end

  private def record_view
    ::Log.info { "page_viewed path=#{request.path}" }
  end
end
```

| Filter | Runs | Typical use |
| --- | --- | --- |
| `before` | Before `call` | Authentication, rate limiting, [webhook signatures](/guide/uploads#reading-the-raw-body), rejecting requests cheaply |
| `after` | After `call` finishes | Auditing, metrics, adding headers |

Filters run in the order they're declared. They work with the raw request — headers, `request.path`, `request.route_params`. Input is validated inside `call`, so load records there, after `validate`, rather than in a filter.

::: tip Authenticate in a before filter
A `before` filter runs before a JSON body or a multipart upload is read, so it can reject a request cheaply. Put authentication there, in a base class for the actions that need it — see [Protecting a group of actions](#protecting-a-group-of-actions).
:::

## The request lifecycle

For every matching request, Runcobo runs these steps in order:

<Flow>
  <FlowStep title="before" note="Authentication, rate limits. Can halt the request." />
  <FlowStep title="call" code="validate(...)" note="Invalid input → errors are sent, the block stops." />
  <FlowStep title="after" note="Auditing, metrics, headers." />
</Flow>

`after` filters run only when `call` reaches its end. They're skipped when:

- a `before` filter [halts the request](#halting-a-request) — `call` doesn't run either;
- `validate` fails — Runcobo responds with the errors (`422`, or `400`/`413`/`415` for an unreadable body) and the rest of `call` is skipped. Every `before` filter has already run by then;
- `call` returns early with `return`;
- an exception is raised — a [`rescue_from`](/guide/errors#known-exceptions-rescue-from) handler or the error handler responds instead.

Uploaded temporary files are always cleaned up at the end, whatever happened.

## Halting a request

To stop processing, write a response and return `byebye`. The blog's admin check does this when the token is missing or wrong:

```crystal [src/actions/admin_action.cr]
require "crypto/subtle"

# Actions that change posts. They require `Authorization: Bearer <token>`,
# where the token is the BLOG_ADMIN_TOKEN environment variable.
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

When a `before` filter returns `byebye`, the remaining filters, the `call` block and every `after` filter are skipped. When an `after` filter returns it, the remaining after filters are skipped.

Any other return value — `nil`, `true`, a record — means "carry on".

## Rate limits

`rate_limit` is a `before` filter written for you. It runs in declaration order with the others and halts the request with a `429` when the client is over the limit:

```crystal
class Sessions::CreateSession < Blog::BaseAction
  post "/sessions"
  rate_limit to: 10, within: 1.minute

  # ...
end
```

See [Rate limiting](/guide/security#rate-limiting) for `by:`, `name:` and the response.

## Protecting a group of actions

Declare the filter on an abstract class, and have the actions that need it inherit from that class. In the blog, `Blog::AdminAction` (above) holds the admin check. The actions that change posts inherit from it; the others inherit from `Blog::BaseAction` and stay public:

```crystal [src/actions/posts/create_post.cr]
class Posts::CreatePost < Blog::AdminAction
  post "/posts"

  call do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

The class an action inherits from tells you whether it's protected. A new action is protected by choosing its parent, not by remembering to add a filter.

## Inheritance

Filters declared on a base class run for every subclass, before the subclass's own filters. For `Posts::CreatePost`, `Blog::BaseAction`'s `set_locale` runs first, then `Blog::AdminAction`'s `authenticate`, then any filter the action declares itself.

A subclass's filters also run when it inherits its `call` block from a parent action.

### Skipping an inherited filter

Use `skip` for a single action that doesn't need an inherited filter:

```crystal
class Feeds::ShowFeed < Blog::BaseAction
  get "/feed.xml"
  skip set_locale   # the feed is the same for every reader

  # ...
end
```

`skip` removes a `before` or `after` filter by name for this action and its subclasses. Skipping a filter that isn't declared is a compile error, so a renamed filter can't silently stay active.

Don't use `skip` to open up a whole group of actions: have them inherit from a class that doesn't declare the filter.

## Request-wide middleware

Filters are per action. For behavior that applies to every request — including unmatched routes and static files — write an `HTTP::Handler` instead. See [Server & Middleware](/guide/server#custom-handlers).
