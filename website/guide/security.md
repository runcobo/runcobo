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
| HTML injection in templates | Water escapes text inside tags; Jbuilder encodes JSON |
| Leaking errors | Unhandled exceptions become a bare `500`; messages and stack traces stay in the log ([errors](/guide/errors#unhandled-exceptions)) |
| Spoofed client IPs | `X-Forwarded-*` headers are ignored until you list trusted proxies ([proxies](/guide/proxies)) |
| Path traversal | Static files resolve strictly inside their directory; `..`, encoded `..` and outside symlinks are "not found" ([static files](/guide/static-files)) |
| Leftover uploads | Temporary upload files are deleted at the end of every request |

## Validate every input

Read input only through `validate`. It checks the path, query and body together and gives you typed values:

```crystal
call do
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

Put authentication in a `before` [filter](/guide/filters), usually on a base class, and fail closed:

```crystal [src/actions/admin_action.cr]
require "crypto/subtle"

abstract class Blog::AdminAction < Blog::BaseAction
  before authenticate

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

- A `before` filter runs before the body is read, so an unauthenticated client can't make the server parse a large upload.
- **Fail closed:** a missing configuration value must deny, not allow.
- Compare secrets with `Crypto::Subtle.constant_time_compare`, not `==`, so response timing doesn't reveal how much of a token was right.
- Prefer one protected base class over remembering a filter on every action. Opt specific actions out with [`skip`](/guide/filters#skipping-an-inherited-filter), so the exceptions are explicit.
- **Authorization is separate:** after authenticating, check that *this* user may touch *this* record, typically by including the owner in the query (`WHERE id = $1 AND author_id = $2`).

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

A URL from a user can still be `javascript:...` after escaping; accept only `http://` and `https://` URLs in the contract (for example with a rule) before rendering them as links.

JSON from [Jbuilder](/guide/views#jbuilder) or `render_json` is always properly encoded.

## CSRF and cookies

Runcobo has no built-in sessions, so there's nothing to forge by default. An API authenticated with a header (`Authorization: Bearer ...`) isn't exposed to cross-site request forgery, because browsers don't attach that header automatically.

If you authenticate HTML forms with a cookie, protect state-changing requests yourself:

- keep the session in a [`Runcobo::EncryptedCookie`](#encrypted-cookies), which sets `HttpOnly`, `Secure` and `SameSite=Lax` for you,
- accept changes only through `POST`, `PATCH`, `PUT` and `DELETE`, never `GET`,
- and check a CSRF token, or the `Origin` header, in a `before` filter.

### Encrypted cookies

Declare each cookie once, with its name, secret and lifetime, and read, write and delete it by that name:

```crystal [src/app.cr]
module Blog
  SESSION_COOKIE = Runcobo::EncryptedCookie.new("session", secret: ENV["SESSION_SECRET"], expires_in: 14.days)
end
```

```crystal
Blog::SESSION_COOKIE.write(context, user.id.to_s) # sign in
Blog::SESSION_COOKIE.read?(context)               # in a before filter: "42", or nil
Blog::SESSION_COOKIE.delete(context)              # sign out
```

- **The value is encrypted** with a [`MessageEncryptor`](#signed-and-encrypted-messages): clients can't read or change it. `read?` returns `nil` when there's no cookie, or it was changed, has expired, or came from another cookie — the cookie's name is the encryption purpose.
- **`expires_in`** sets both the cookie's `Max-Age` and the value's expiry, so they always agree. Without it, the cookie lasts until the browser closes and its value never expires.
- **Attributes:** always `HttpOnly`; `Secure` when the request came over HTTPS (behind a proxy, list it in [trusted proxies](/guide/proxies)); `SameSite=Lax` unless you pass `same_site: :strict` or `:none` (which always adds `Secure`); `Path=/` unless you pass `path:`, and `domain:` if you need one.
- **`delete`** uses the same path and domain as `write`, so the browser really removes the cookie.
- **Size:** `write` raises if the cookie would be over 4 KB, which browsers drop without an error. Keep an ID in the cookie, not a whole record.
- **`old_secrets:`** rotates the secret, as for `MessageEncryptor`.

Wrap it in your base action once, so actions read like the domain:

```crystal
abstract class Blog::BaseAction < ::BaseAction
  private def current_user_id? : Int64?
    Blog::SESSION_COOKIE.read?(context).try(&.to_i64?)
  end
end
```

## Signed and encrypted messages

To hand a value to a client and trust it when it comes back — a password-reset link, a signed download URL, an invitation — sign or encrypt it with a secret. (For a cookie, use [`EncryptedCookie`](#encrypted-cookies), which is built on these.)

| | Client can read it | Client can change it |
| --- | --- | --- |
| `Runcobo::MessageVerifier` (HMAC-SHA256) | yes | no |
| `Runcobo::MessageEncryptor` (AES-256-GCM) | no | no |

Create each one once, when the app starts — creating one derives its keys:

```crystal [src/app.cr]
module Blog
  RESET_LINKS = Runcobo::MessageVerifier.new(ENV["SESSION_SECRET"])
  INVITES     = Runcobo::MessageEncryptor.new(ENV["SESSION_SECRET"])
end
```

```crystal
token = Blog::RESET_LINKS.generate(user.id.to_s, purpose: "password_reset", expires_in: 30.minutes)

if user_id = Blog::RESET_LINKS.verify?(input.token, purpose: "password_reset")
  # trusted: this server made the token for this purpose, and it hasn't expired
end
```

- **Values are strings.** Store structured data as JSON: `encrypt(data.to_json, ...)`, then `Data.from_json(value)`.
- **Every token has a `purpose`**, and only verifies for that purpose — a password-reset token can't be used as a session.
- **`expires_in`** is optional; without it a token never expires.
- **`verify?` and `decrypt?` return `nil`** for a token that was changed, has expired or has another purpose, without saying which. `verify` and `decrypt` raise `Runcobo::InvalidMessage` instead.
- **Secrets** must be at least 32 bytes of random data. `cobo dev` generates one with [`secret_environment`](/cli/configuration); generate a production one with `crystal eval 'puts Random::Secure.urlsafe_base64(48)'`.
- **To rotate a secret**, pass the previous ones as `old_secrets: [ENV["OLD_SESSION_SECRET"]]`: new tokens use the new secret, and old tokens keep working until you remove the old one.

A token can be revoked only by expiring or by rotating the secret. To make a password-reset link stop working once it's used, put something that changes into the value — the user's `updated_at`, say — and compare it when the token comes back.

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
- `cobo dev` can generate a development secret for you ([`secret_environment`](/cli/configuration)); production needs its own.
- Don't log tokens, passwords or full request bodies. Runcobo's request log has the method, path, status and duration — not headers or bodies.

## Security headers

Set the headers your application needs in a `before` filter on the base action — before anything is written, so they're always sent — or in a [handler](/guide/server#custom-handlers) for every response:

```crystal
abstract class Blog::BaseAction < ::BaseAction
  before security_headers

  private def security_headers
    headers = context.response.headers
    headers["X-Content-Type-Options"] = "nosniff"
    headers["Referrer-Policy"] = "strict-origin-when-cross-origin"
    headers["X-Frame-Options"] = "DENY"
  end
end
```

HTML applications should also set a `Content-Security-Policy`.

## Rate limiting

Runcobo doesn't limit request rates. Do it at the proxy or load balancer, or in a `before` filter keyed by `request.remote_ip` (with [trusted proxies](/guide/proxies) configured) or by the authenticated user.

## Checklist

- [ ] Every action reads input with `validate`, and contracts bound sizes and ranges.
- [ ] No SQL is built by string interpolation.
- [ ] Authentication is a `before` filter on a base class, and fails closed.
- [ ] Records are scoped to the user who may access them.
- [ ] Untrusted values never go into Water attributes or `text` unescaped.
- [ ] Cookie-authenticated forms check a CSRF token or `Origin`.
- [ ] Only real proxies are trusted; production is HTTPS only.
- [ ] Secrets come from the environment and never reach the log.
