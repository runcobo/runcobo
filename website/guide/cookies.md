---
description: Keep a visitor's session, set plain and encrypted cookies from actions, and sign or encrypt values you hand to clients — password-reset links, signed URLs, invitations — with MessageVerifier and MessageEncryptor.
---

# Cookies & Sessions

Every action has `session` for a signed-in visitor and `cookies` for any other cookie. Both are read only when an action first calls them, so actions that don't use them pay nothing. To hand any other value to a client and trust it when it comes back, [sign or encrypt it](#signed-and-encrypted-messages).

They need a secret in `SESSION_SECRET` (see [Secrets](#secrets)). With `secret_environment: SESSION_SECRET` in `runcobo.yml`, `cobo dev` sets one for development.

The examples assume an app with users, such as the blog with sign-in added.

## Session

The session keeps a few values in one encrypted cookie, `_session`. Set a value and read it back with its type:

```crystal
session.set :user_id, user.id          # sign in
session.get?(:user_id, Int64)          # => Int64?
session.get(:user_id, Int64)           # raises KeyError if it's missing
session.get?(:locale)                  # without a type, String?
session.delete :locale
session.clear                          # sign out: deletes the cookie
```

- **Values** are `String`, `Int32`, `Int64`, `Float64` or `Bool`. `get?` returns `nil` when the value is missing or has another type, and the compiler makes you handle that `nil`. Keep IDs in the session, not records: a cookie holds 4 KB.
- **It is encrypted:** clients can neither read nor change it. A changed or expired cookie reads as an empty session.
- **It lasts 14 days** from the last change. `Runcobo.session expires_in: 30.days` changes that, and `secret:` and `cookie_name:` the other defaults, once in `src/app.cr`.
- **Cross-site requests are refused.** On a request other than `GET`, `HEAD` or `OPTIONS`, the first use of `session` checks that the browser sent it from your site, by `Sec-Fetch-Site` (sent by every current browser) or else `Origin`, and answers a cross-site one with a `403`. This is what protects forms against [CSRF](/guide/security#csrf-and-cookies). Clients that send neither header, such as a mobile app, aren't browsers and are let through.

Read the session in one place, so the key is written once:

```crystal [src/actions/base_action.cr]
abstract class Blog::BaseAction < ::BaseAction
  private def current_user_id? : Int64?
    session.get?(:user_id, Int64)
  end
end
```

### A sign-in you can revoke

Signing out deletes the cookie from the browser, but a copied cookie keeps working until it expires. To end a sign-in from the server — sign out everywhere, or after a password change — keep sign-ins in a table and only the row's ID in the session, as Rails 8's authentication generator does:

```sql [db/migrations/20261220120000_create_sessions.sql]
-- migrate:up
CREATE TABLE sessions (
  id BIGSERIAL PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- migrate:down
DROP TABLE sessions;
```

With queries `create_session`, `get_session?`, `delete_session` and `delete_user_sessions` written for it ([Database](/guide/database)):

```crystal
session.set :session_id, store.create_session(user_id: user.id).id    # sign in

private def current_user_id? : Int64?                                  # in the base action
  if id = session.get?(:session_id, Int64)
    store.get_session?(id: id).try(&.user_id)
  end
end

store.delete_session(id: session.get(:session_id, Int64))              # sign out here
session.clear
store.delete_user_sessions(user_id: user.id)                           # sign out everywhere
```

## Cookies

`cookies` sets and reads other cookies:

```crystal
cookies.set :theme, "dark"                             # until the browser closes
cookies.set :theme, "dark", expires_in: 365.days
cookies.get?(:theme)                                   # => "dark", or nil
cookies.get(:theme)                                    # raises KeyError if it's missing
cookies.delete :theme
cookies.clear                                          # every cookie the request sent

cookies.encrypted.set :cart, cart.id.to_s, expires_in: 7.days
cookies.encrypted.get?(:cart)
```

- **Attributes:** `HttpOnly` unless you pass `http_only: false` for a value JavaScript reads; `Secure` when the request came over HTTPS (behind a proxy, list it in [trusted proxies](/guide/proxies)); `SameSite=Lax` unless you pass `same_site: :strict` or `:none` (which always adds `Secure`); `Path=/` unless you pass `path:`, and `domain:` if you need one.
- **`get?` sees what this request set**, so a value set in a `before` filter reads back in `call`.
- **`delete` needs the same `path` and `domain`** the cookie was set with, or the browser keeps it.
- **`clear` deletes only what it can see.** A request carries cookie names and values, not their path or domain, so `clear` deletes each with the default `Path=/`. It also deletes the session and any cookie that other scripts on your domain set. To sign out, use `session.clear`.
- **`cookies.encrypted`** encrypts with `SESSION_SECRET`, so clients can neither read nor change the value, and `set` raises if the cookie would be over 4 KB, which browsers drop without an error.

## Encrypted cookies outside an action

`session` and `cookies` belong to actions. To read or write an encrypted cookie anywhere else you have an `HTTP::Server::Context`, such as a handler, declare it once with `Runcobo::EncryptedCookie`:

```crystal [src/app.cr]
module Blog
  PREVIEW_COOKIE = Runcobo::EncryptedCookie.new("preview", secret: ENV["SESSION_SECRET"], expires_in: 1.hour)
end
```

```crystal
Blog::PREVIEW_COOKIE.write(context, "draft-7")
Blog::PREVIEW_COOKIE.read?(context)        # => "draft-7", or nil
Blog::PREVIEW_COOKIE.delete(context)
```

It has the same attributes as `cookies.encrypted`, with `expires_in:`, `path:`, `domain:`, `same_site:` and `old_secrets:` on `new`. The cookie's name is its encryption purpose, so a value can't be moved from one cookie to another.

## Signed and encrypted messages

To hand a value to a client and trust it when it comes back — a password-reset link, a signed download URL, an invitation — sign or encrypt it with a secret. (For a cookie, use [`session`](#session) or [`cookies.encrypted`](#cookies), which are built on these.)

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

A token can be revoked only by expiring or by rotating the secret. To make a password-reset link stop working once it's used, put something that changes into the value — the user's `updated_at`, say — and compare it when the token comes back.

## Secrets

Secrets must be at least 32 bytes of random data. For development, add `secret_environment: SESSION_SECRET` to `runcobo.yml` and `cobo dev` generates one (see [Configuration](/cli/configuration)); generate a production one with:

```sh
crystal eval 'puts Random::Secure.urlsafe_base64(48)'
```

### Rotating a secret

Pass the previous secrets as `old_secrets: [ENV["OLD_SESSION_SECRET"]]`: new tokens and cookies use the new secret, and old ones keep working until you remove the old secret.
