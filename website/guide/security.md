---
description: What Runcobo protects by default, what your app must decide, and a checklist before you go live.
---

# Security

Runcobo closes the common holes by default and leaves the rest visible in your code.

## Already taken care of

| Risk | What happens |
| --- | --- |
| Unexpected input | [Contracts](/guide/contracts) check it and drop what you didn't declare |
| Huge bodies | Over 1 MiB, refused with a `413` before they're read ([change it](/guide/uploads#change-the-size-limit)) |
| SQL injection | Generated queries send values separately from the SQL |
| Markup in a title | Water escapes text, Jbuilder encodes JSON. [ECR doesn't](#escape-html) |
| Forged forms | Actions that use [`session`](/guide/cookies#forms-are-protected) refuse cross-site requests |
| Error details | The client sees a plain `500`. The message stays in [your log](/guide/errors) |
| Faked IP addresses | `X-Forwarded-*` headers are ignored until you [trust a proxy](/guide/proxies) |
| Paths such as `../../etc` | [Static files](/guide/static-files) never leave their folder |

The rest of this page is what you decide.

## Check who is asking

Do it in a `before` [filter](/guide/filters), in the base action. This one, from the blog, checks an admin token:

```crystal [src/actions/base_action.cr]
require "crypto/subtle"

abstract class Blog::BaseAction < ::BaseAction
  private def authenticate
    expected = ENV["BLOG_ADMIN_TOKEN"]?
    given = request.headers["Authorization"]?.try(&.lchop?("Bearer "))
    unless expected && !expected.empty? && given && Crypto::Subtle.constant_time_compare(given, expected)
      render_json({error: "unauthorized"}, status_code: 401)
      return byebye
    end
  end
end
```

- **It fails closed.** If nobody configured a token, everyone is refused.
- **It compares in constant time.** With `==`, response times would hint at how much of a guess was right.
- **It runs before the body is read,** so a stranger can't make the server parse a large upload.

Use it on an action with `before: authenticate`. If most of a class needs it, put `before authenticate` at the top and [`skip:`](/guide/filters#protect-a-whole-class) the exceptions. Then a new action starts out protected.

Knowing who someone is doesn't say what they may touch. Put the owner in the query, so a wrong ID finds nothing: `WHERE id = sqlc.arg(id) AND user_id = sqlc.arg(user_id)`.

## Rate limiting

Cap how often a client may call an action:

```crystal
abstract class Sessions < Blog::BaseAction
  post "/sessions", :create_session, rate_limit: {to: 10, within: 1.minute} do
    # ...
  end
end
```

Over the limit, the client gets a `429` with `Retry-After`. Override `rate_limited(retry_after)` in a base action to send something else.

A client is an IP address unless you say otherwise. `by:` takes any expression, and a second limit needs a `name:`:

```crystal
abstract class Reports < Blog::BaseAction
  rate_limit to: 100, within: 1.hour, by: request.headers["X-Api-Key"]?, name: "api_key"
  # ...
end
```

A limit at the top of a class covers all its actions, and each action counts on its own. When `by:` is `nil`, the request isn't counted.

::: warning Count failed sign-ins
A filter at the top of a class runs before an action's own `rate_limit:`. With `before authenticate` up there, a wrong token is refused before the limit sees it, so guessing is never slowed down. Write the `rate_limit` line above `before authenticate`, or put `before: authenticate` on the action. [Order of filters](/guide/filters#order).
:::

Counts live in memory, in fixed windows. Each process counts for itself, and a restart starts again from zero. For one limit across processes, set it at the proxy. Behind a proxy, list it as [trusted](/guide/proxies), or every request seems to come from the same address.

In specs, counts start from zero in each example. `dispatch` has no client address, so test a limit through `by:`.

## Validate input

Read input only with `validate`. Values in `request.query_params` and `request.route_params` are unchecked text.

Give everything a bound: `max_size:` on text, `lteq:` on numbers, `allowed_values:` on choices. Otherwise someone will send a 1 MB title or ask for a million rows.

`validate(Contract, strict: true)` refuses fields you didn't declare, which catches typos and attempts to set something they shouldn't.

## Keep SQL and values apart

`sqlc.arg(title)` becomes a parameter, never text in the SQL. If you write database code by hand, do the same, and never build SQL with `#{...}`.

For optional filters, use [one fixed query](/guide/query-recipes#optional-filters). For a sort order chosen by the client, accept only names from a list, and pick the column with a `CASE` in the query.

## Escape HTML

[Water](/guide/views#water) escapes the text inside a tag, but not its attributes, nor what you write with `text`:

```crystal
h1 post.title                                                       # escaped
a %|href="/posts/#{post.id}"|, post.title                           # an ID is safe
a %|href="#{HTML.escape(user.website)}" rel="nofollow"|, user.name  # escape the rest
```

[ECR](/guide/views#ecr) escapes nothing. Write `<%= h(post.title) %>`.

A link can be dangerous even when escaped: `javascript:...` is a valid URL. Accept only `http://` and `https://` addresses, with a [rule](/guide/contracts#rules) in the contract.

## Cookies and forms

If you sign people in with [`session`](/guide/cookies#session), forms on other sites can't act for them. Change data only with `POST`, `PUT`, `PATCH` and `DELETE`, because `GET` requests aren't checked.

If you keep a sign-in in a cookie of your own, check the `Origin` header in a filter yourself. An API that reads `Authorization` isn't exposed: browsers don't add that header on their own.

## CORS

Browsers let a page call only its own site, unless the other site agrees. If a front end on another address needs your API, list that address:

```crystal [src/main.cr]
Runcobo.start(handlers: [
  Runcobo::LogHandler.new,
  Runcobo::CORSHandler.new(origins: ["https://app.example.com"]),
  Runcobo::ErrorHandler.new,
  Blog::RouteHandler.new(store),
  Runcobo::RouteNotFoundHandler.new,
] of HTTP::Handler)
```

Put it right after `LogHandler`. It answers the browser's `OPTIONS` checks, so they never reach your routes, and error responses keep the headers a browser needs to read them.

| Option | Default | |
| --- | --- | --- |
| `origins` | required | Exact addresses without a trailing slash, regular expressions that match a whole address, or `"*"` |
| `methods` | `GET HEAD POST PUT PATCH DELETE` | What the front end may use |
| `headers` | `Accept Authorization Content-Type` | Headers it may send |
| `expose_headers` | `X-Request-Id` | Headers its scripts may read |
| `credentials` | `false` | Send cookies. Not allowed with `"*"` |
| `max_age` | `2.hours` | How long a browser remembers the answer. `nil` leaves it to the browser |

CORS doesn't keep anyone out. Requests from elsewhere still run; the browser only hides the answer. Deciding who may do what stays with your filters.

## Response headers

Set the ones you want in a filter on the base action, or in a [handler](/guide/server#write-a-handler) to cover every response:

```crystal
abstract class Blog::BaseAction < ::BaseAction
  before security_headers

  private def security_headers
    headers = response.headers
    headers["X-Content-Type-Options"] = "nosniff"
    headers["Referrer-Policy"] = "strict-origin-when-cross-origin"
    headers["X-Frame-Options"] = "DENY"
  end
end
```

A site with HTML pages should also send a `Content-Security-Policy`.

## Secrets

Read them from environment variables and don't commit them. Production needs its own, [at least 32 random bytes](/guide/cookies#secrets). Runcobo logs the method, path, status and time of a request, never its headers, body or query string. Keep it that way in your own log lines.

## Before you go live

- [ ] Every action reads its input with `validate`, and sizes have limits.
- [ ] No SQL is built with `#{...}`.
- [ ] Authentication is a `before` filter that fails closed.
- [ ] Sign-in attempts are rate limited, and failed ones are counted.
- [ ] Queries for private records include their owner.
- [ ] Nothing from a user goes into a Water attribute, `text` or ECR unescaped.
- [ ] Only your own proxies are trusted, and the app is served over HTTPS.
- [ ] Secrets come from the environment and never reach the log.
