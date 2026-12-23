---
description: What Runcobo protects against by default, and what your application must do — input, SQL, HTML escaping, authentication, CSRF, proxies, secrets and headers.
---

# Security

Runcobo closes the common holes by default and leaves the rest visible in your code. This page lists both: what you get for free, and what each application must decide.

## What Runcobo does for you

| Risk | Default |
| --- | --- |
| Malformed or unexpected input | [Contracts](/guide/contracts) check types and constraints; JSON is never coerced; undeclared fields are dropped |
| Huge request bodies | Bodies over **1 MiB** are rejected with `413` before they're buffered ([limits](/guide/uploads#body-size-limit)) |
| SQL injection | Generated queries always send values as bind parameters ([database](/guide/database)) |
| HTML injection in templates | Water escapes text inside tags; Jbuilder encodes JSON; ECR templates escape with `h(value)` |
| Leaking errors | Unhandled exceptions become a bare `500`; messages and stack traces stay in the log ([errors](/guide/errors#unhandled-exceptions)) |
| Spoofed client IPs | `X-Forwarded-*` headers are ignored until you list trusted proxies ([proxies](/guide/proxies)) |
| Path traversal | Static files resolve strictly inside their directory; `..`, encoded `..` and outside symlinks are "not found" ([static files](/guide/static-files)) |
| Leftover uploads | Temporary upload files are deleted at the end of every request |

## Validate every input

Read input only through `validate`. It checks the path, query and body together and gives you typed values:

```crystal
patch "/posts/:id", :update_post, before: authenticate do
  input = validate(UpdatePostContract)   # anything below this line has valid input
  # ...
end
```

- Constrain sizes and ranges in the contract — `max_size:`, `gteq:`, `lteq:`, `allowed_values:` — so a client can't send a 10 MB title or `per_page=1000000`.
- Fields the contract doesn't declare are ignored. Pass `strict: true` to reject them instead, which catches typos and mass-assignment attempts early.
- Avoid reading `request.query_params` or `request.route_params` directly: those values are unchecked strings.

## Write SQL with parameters

Every value in a generated query is a bind parameter — `sqlc.arg(title)` becomes `$1`, never pasted into the SQL text:

```sql
-- name: GetPost :one
SELECT id, title FROM posts WHERE id = sqlc.arg(id);
```

Keep it that way: don't build SQL strings with interpolation in hand-written code. For optional filters, use a fixed query with `sqlc.narg` ([recipe](/guide/query-recipes#optional-filters)) instead of concatenating `WHERE` clauses. An `ORDER BY` column chosen by the client must come from a fixed list, for example with `allowed_values:` in the contract and a `CASE` in the query.

## Authenticate before reading the body

Put authentication in a `before` [filter](/guide/filters), defined in the base action, and fail closed:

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

Ask for it on an action with `before: authenticate`, or for a whole class with `before authenticate` above its actions.

- A `before` filter runs before the body is read, so an unauthenticated client can't make the server parse a large upload.
- **Fail closed:** a missing configuration value must deny, not allow.
- Compare secrets with `Crypto::Subtle.constant_time_compare`, not `==`, so response timing doesn't reveal how much of a token was right.
- When most of a class needs signing in, protect the class and opt the public actions out with [`skip:`](/guide/filters#skipping-an-inherited-filter), so the exceptions are explicit and a new action starts out protected.
- **Authorization is separate:** after authenticating, check that *this* user may touch *this* record, typically by including the owner in the query (`WHERE id = sqlc.arg(id) AND user_id = sqlc.arg(user_id)`).

## Escaping HTML

[Water](/guide/views#water) escapes text passed to a tag, so this is safe with any title:

```crystal
h1 post.title        # <h1>&lt;script&gt;...</h1>
```

Two places are **not** escaped:

- **Attributes** — the `%|...|` string is written as is. Interpolate only values you control, such as numeric IDs, or escape them with `HTML.escape`:

  ```crystal
  a %|href="/posts/#{post.id}"|, post.title                         # an Int64: safe
  a %|href="#{HTML.escape(user.website)}" rel="nofollow"|, user.name  # escaped
  ```

- **`text`** — writes raw HTML. Use it for markup you wrote, never for user input.

[ECR](/guide/views#ecr) templates print `<%= %>` values as they are. Escape anything that comes from a user with `h`:

```erb
<h1><%= h(post.title) %></h1>
```

A URL from a user can still be `javascript:...` after escaping; accept only `http://` and `https://` URLs in the contract (for example with a rule) before rendering them as links.

JSON from [Jbuilder](/guide/views#jbuilder) or `render_json` is always properly encoded.

## CSRF and cookies

An API authenticated with a header (`Authorization: Bearer ...`) isn't exposed to cross-site request forgery, because browsers don't attach that header automatically.

If you sign users in with [`session`](/guide/cookies#session), forms are protected for you:

- the session cookie is `HttpOnly`, `Secure` over HTTPS and `SameSite=Lax`,
- and on a request other than `GET`, `HEAD` or `OPTIONS`, the first use of `session` checks `Sec-Fetch-Site` (or `Origin` from older browsers) and answers a cross-site request with a `403`.

Accept changes only through `POST`, `PATCH`, `PUT` and `DELETE`, never `GET`: `GET` requests aren't checked. If you keep a sign-in in a cookie of your own instead, check `Origin` in a `before` filter yourself.

To hand any other value to a client and trust it when it comes back — a password-reset link, a signed URL — sign or encrypt it with [`MessageVerifier` or `MessageEncryptor`](/guide/cookies#signed-and-encrypted-messages), so a client can't forge or change it. See [Cookies & Sessions](/guide/cookies) for both.

## CORS

Runcobo sends no CORS (Cross-Origin Resource Sharing) headers by default, so browsers block cross-origin calls to your API. If a front end on another origin needs access, add `Runcobo::CORSHandler` with exactly the origins that need it, right after `LogHandler`:

```crystal [src/main.cr]
Runcobo.start(handlers: [
  Runcobo::LogHandler.new,
  Runcobo::CORSHandler.new(origins: ["https://app.example.com"]),
  Runcobo::ErrorHandler.new,
  Blog::RouteHandler.new(store),
  Runcobo::RouteNotFoundHandler.new,
] of HTTP::Handler)
```

- **Preflight** `OPTIONS` requests are answered by the handler (`204`, or `403` for another origin) and never reach your routes.
- **Other requests** from an allowed origin get `Access-Control-Allow-Origin` with that origin and `Vary: Origin`. Requests from other origins still run — CORS only stops the browser from showing the response to the page — so authorization stays your filters' job.
- **Errors** rendered by `ErrorHandler` keep the CORS headers, so the front end sees the `500` instead of a CORS failure.

| Option | Default | |
| --- | --- | --- |
| `origins` | required | Exact origins (`"https://app.example.com"`, no trailing slash), regular expressions matched against the whole origin (`/https:\/\/[a-z0-9-]+\.preview\.example\.com/`), or `"*"` |
| `methods` | `GET HEAD POST PUT PATCH DELETE` | Methods preflight allows |
| `headers` | `Accept Authorization Content-Type` | Request headers preflight allows |
| `expose_headers` | `X-Request-Id` | Response headers scripts may read |
| `credentials` | `false` | Let browsers send cookies; not allowed with `"*"` |
| `max_age` | `2.hours` | How long browsers cache a preflight answer; `nil` leaves it to the browser |

Read the origins from the environment so each deployment lists its own: `origins: ENV["CORS_ORIGINS"].split(',')`.

## Behind a proxy

Configure [trusted proxies](/guide/proxies) only for the load balancers actually in front of the app. Trusting a range that clients can reach lets them choose their own `remote_ip`, which breaks rate limits and audit logs.

Terminate TLS at the proxy or with Runcobo's [TLS options](/guide/server#tls), and serve the app only over HTTPS in production.

## Secrets

- Read secrets from environment variables, as the [deployment guide](/guide/deployment#_2-configure-with-environment-variables) does. Don't commit them.
- `cobo dev` can generate a development secret for you ([`secret_environment`](/cli/configuration)); production needs its own, of at least 32 random bytes ([how to make one](/guide/cookies#secrets)).
- Don't log tokens, passwords or full request bodies. Runcobo's request log has the method, path, status and duration — not headers or bodies.

## Security headers

Set the headers your application needs in a `before` filter on the base action — before anything is written, so they're always sent — or in a [handler](/guide/server#custom-handlers) for every response:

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

HTML applications should also set a `Content-Security-Policy`.

## Rate limiting

`rate_limit` caps how often a client may call an action. Write it on an action, or at the top of a class to limit every action in it; each action still counts on its own:

```crystal
abstract class Sessions < Blog::BaseAction
  rate_limit to: 100, within: 1.hour, by: request.headers["X-Api-Key"]?, name: "api_key"

  post "/sessions", :create_session, rate_limit: {to: 10, within: 1.minute} do
    # ...
  end
end
```

::: warning Failed sign-ins behind a class's filter aren't counted
An action's `rate_limit:` runs before the action's own filters but **after** filters at the top of its class. With `before authenticate` up there, a request with a wrong token is refused before the limit sees it, so guessing tokens is never slowed down. To count those requests, write `rate_limit` above `before authenticate` in the class, or put `before: authenticate` on the action — see [Rate limits](/guide/filters#rate-limits).
:::

`by` is evaluated in the action and defaults to `request.remote_ip`; a request for which it is `nil` isn't counted by that limit. Configure [trusted proxies](/guide/proxies) behind a load balancer. Give each limit on an action its own `name`. A request over a limit gets a `429` with `Retry-After`; override `rate_limited(retry_after)` on a base action to render something else.

Counts are kept in memory in fixed windows, per process: with several processes, each counts on its own, and a restart starts over. For one limit across processes, limit at the proxy instead.

In specs, counts start from zero in every example, and the OpenAPI checks don't ask you to declare the `429`. A request made with `dispatch` has no client address, so test a limit through a `by:` value the request carries, such as its `X-Api-Key` header.

## Checklist

- [ ] Every action reads input with `validate`, and contracts bound sizes and ranges.
- [ ] No SQL is built by string interpolation.
- [ ] Authentication is a `before` filter, and fails closed.
- [ ] Attempts to sign in are rate limited, and the limit runs before the filter that refuses them.
- [ ] Records are scoped to the user who may access them.
- [ ] Untrusted values never go into Water attributes or `text` unescaped.
- [ ] Cookie-authenticated forms use `session`, or check `Origin` themselves.
- [ ] Only real proxies are trusted; production is HTTPS only.
- [ ] Secrets come from the environment and never reach the log.
