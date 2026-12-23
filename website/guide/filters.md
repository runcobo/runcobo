---
description: Run code around an action with before and after filters; halt requests early; protect one action or a whole class; skip inherited filters.
---

# Filters

Filters are methods that run before or after an action. Name them on the action that needs them:

```crystal
abstract class Pages < Blog::BaseAction
  get "/pages/:slug", :show_page, before: set_cache_headers, after: record_view do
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
| `before` | Before the action's block | Authentication, rate limiting, [webhook signatures](/guide/uploads#reading-the-raw-body), rejecting requests cheaply |
| `after` | After the block finishes | Auditing, metrics, adding headers |

`before:`, `after:` and `skip:` take one name or several, `before: [authenticate, load_account]`, and run them in that order. To run a filter for every action of a class, write it [at the top of the class](#filters-for-a-whole-class) instead.

Filters work with the raw request — headers, `request.path`, `request.route_params`. Input is validated inside the block, so load records there, after `validate`, rather than in a filter.

::: tip Authenticate in a before filter
A `before` filter runs before a JSON body or a multipart upload is read, so it can reject a request cheaply. Put authentication there — see [Protecting actions](#protecting-actions).
:::

## The request lifecycle

For every matching request, Runcobo runs these steps in order:

<Flow>
  <FlowStep title="before" note="Authentication, rate limits. Can halt the request." />
  <FlowStep title="The block" code="validate(...)" note="Invalid input → errors are sent, the block stops." />
  <FlowStep title="after" note="Auditing, metrics, headers." />
</Flow>

`after` filters run only when the block reaches its end. They're skipped when:

- a `before` filter [halts the request](#halting-a-request) — the block doesn't run either;
- `validate` fails — Runcobo responds with the errors (`422`, or `400`/`413`/`415` for an unreadable body) and the rest of the block is skipped. Every `before` filter has already run by then;
- the block returns early with `return`;
- an exception is raised — a [`rescue_from`](/guide/errors#known-exceptions-rescue-from) handler or the error handler responds instead.

Uploaded temporary files are always cleaned up at the end, whatever happened.

## Halting a request

To stop processing, write a response and return `byebye`. The blog's admin check does this when the token is missing or wrong:

```crystal [src/actions/base_action.cr]
require "crypto/subtle"

abstract class Blog::BaseAction < ::BaseAction
  # For actions that change posts: `before: authenticate`. They require
  # `Authorization: Bearer <token>`, where the token is the BLOG_ADMIN_TOKEN
  # environment variable.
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

When a `before` filter returns `byebye`, the remaining filters, the block and every `after` filter are skipped. When an `after` filter returns it, the remaining after filters are skipped.

Any other return value — `nil`, `true`, a record — means "carry on".

## Filters for a whole class

A `before`, `after` or `rate_limit` line at the top of a class runs for every action in it:

```crystal [src/actions/accounts.cr]
abstract class Accounts < Blog::BaseAction
  before authenticate
  after record_view

  get "/account", :show_account do
    # ...
  end

  patch "/account", :update_account do
    # ...
  end
end
```

Write these lines **above** the actions. An action takes over the filters declared so far, so one written below would miss it — and a missed `authenticate` is a hole nobody notices. Runcobo makes it a compile error:

```text
before authenticate must be written above the actions of Accounts; Accounts::ShowAccount would not get it
```

### Order

Filters run from the outside in: the base class's, then the class's, then the action's own. For `Posts::CreatePost`, `Blog::BaseAction`'s `set_locale` runs first, then `authenticate` from `before: authenticate`.

## Protecting actions

In the blog, anyone can read posts and only the admin can change them, so each action that writes says so on its own line:

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  get "/posts/:id", :show_post do
    # ...
  end

  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

When most of a class needs signing in, turn it around: `before authenticate` at the top, and `skip: authenticate` on the few actions that are public. A new action is then protected unless you say otherwise.

There's no `only:` or `except:`: a list of names at the top goes out of date when an action is renamed, and hides whether the action you're reading is protected.

## Rate limits

`rate_limit` is a `before` filter written for you. It halts the request with a `429` when the client is over the limit. Give an action its own with `rate_limit:`, or write the line at the top of a class to limit each of its actions:

```crystal [src/actions/sessions.cr]
abstract class Sessions < Blog::BaseAction
  post "/sessions", :create_session, before: check_captcha, rate_limit: {to: 10, within: 1.minute} do
    # ...
  end
end
```

An action's own limit runs before its own filters, so a request that `check_captcha` refuses is counted.

::: warning A class's filters run before an action's limit
Filters at the top of the class come first. In this class, a request with a wrong token is refused by `authenticate` and never reaches the limit, so **failed sign-ins aren't counted** and someone guessing tokens is never slowed down:

```crystal
abstract class Accounts < Blog::BaseAction
  before authenticate

  post "/account/password", :change_password, rate_limit: {to: 10, within: 1.minute} do
    # ...
  end
end
```

To count them, declare the limit first: put `rate_limit to: 10, within: 1.minute` above `before authenticate`, or move the filter to the action, `before: authenticate, rate_limit: {...}`.
:::

See [Rate limiting](/guide/security#rate-limiting) for `by:`, `name:` and the response.

## Skipping an inherited filter

Use `skip:` for a single action that doesn't need an inherited filter:

```crystal
abstract class Feeds < Blog::BaseAction
  get "/feed.xml", :show_feed, skip: set_locale do   # the feed is the same for every reader
    # ...
  end
end
```

It removes a `before` or `after` filter by name. A `skip set_locale` line at the top of a class removes it for all its actions. Skipping a filter that isn't declared is a compile error, so a renamed filter can't silently stay active.

## In an action written as a class

An [action with a class of its own](/guide/actions#an-action-as-a-class) writes the same filters as lines, above `call`. They run in the order they're written, `rate_limit` included:

```crystal
class Posts::ExportPost < Posts
  get "/posts/:id/export"
  rate_limit to: 10, within: 1.minute
  before authenticate

  call do
    # ...
  end
end
```

## Request-wide middleware

Filters are per action. For behavior that applies to every request — including unmatched routes and static files — write an `HTTP::Handler` instead. See [Server & Middleware](/guide/server#custom-handlers).
