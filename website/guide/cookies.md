---
description: Keep a visitor signed in with an encrypted session, set cookies, and hand out links that can't be forged.
---

# Cookies & Sessions

Every action has `session`, for who is signed in, and `cookies`, for everything else:

```crystal
session.set :user_id, user.id          # sign in
session.get?(:user_id, Int64)          # => Int64?
session.clear                          # sign out

cookies.set :theme, "dark", expires_in: 365.days
cookies.get?(:theme)                   # => "dark", or nil
```

They need a secret in the environment variable `SESSION_SECRET`. `cobo dev` sets one for you. For production, [make your own](#secrets).

## Session

The session is a few values in one encrypted cookie. The visitor can't read or change it.

Values are `String`, `Int32`, `Int64`, `Float64` or `Bool`. Say which when you read one:

```crystal
session.get?(:user_id, Int64)          # nil if it's missing or another type
session.get(:user_id, Int64)           # raises KeyError instead
session.get?(:locale)                  # a String?, if you don't say
session.delete :locale
```

Keep IDs in it, not records: a cookie holds 4 KB. Read it in one place, so the key is written once:

```crystal [src/actions/base_action.cr]
private def current_user_id? : Int64?
  session.get?(:user_id, Int64)
end
```

It lasts 14 days from the last change. To change that, call this once in `src/app.cr`:

```crystal
Runcobo.session expires_in: 30.days
```

### Forms are protected

When a form or script on another site sends a request to yours, the browser adds your cookies. That's cross-site request forgery, and `session` guards against it. On any request other than `GET`, `HEAD` or `OPTIONS`, the first use of `session` checks where the request came from, and answers a cross-site one with a `403`. There's no token to put in your forms.

It reads `Sec-Fetch-Site`, which current browsers send, or `Origin`. A client that sends neither, such as a mobile app, isn't a browser and is let through.

### Sign out everywhere

`session.clear` removes the cookie from this browser. A copy of the cookie would still work until it expires. To end a sign-in from the server, keep sign-ins in a table and only the row's ID in the session:

```sql
CREATE TABLE sessions (
  id BIGSERIAL PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

With [queries](/guide/database) to create, find and delete rows:

```crystal
session.set :session_id, store.create_session(user_id: user.id).id    # sign in

private def current_user_id? : Int64?                                  # in the base action
  if id = session.get?(:session_id, Int64)
    store.get_session?(id: id).try(&.user_id)
  end
end

store.delete_user_sessions(user_id: user.id)                           # sign out everywhere
```

## Cookies

```crystal
cookies.set :theme, "dark"                    # until the browser closes
cookies.set :theme, "dark", expires_in: 365.days
cookies.get?(:theme)
cookies.get(:theme)                           # raises KeyError if it's missing
cookies.delete :theme

cookies.encrypted.set :cart, cart.id.to_s, expires_in: 7.days
cookies.encrypted.get?(:cart)
```

`cookies.encrypted` hides the value from the visitor, with the same secret as the session.

| Attribute | Default | Change it with |
| --- | --- | --- |
| `HttpOnly` | On: scripts can't read it | `http_only: false` |
| `Secure` | On when the request came over HTTPS | Behind a proxy, list it as [trusted](/guide/proxies) |
| `SameSite` | `Lax` | `same_site: :strict` or `:none` |
| `Path` | `/` | `path:` |
| `Domain` | This host only | `domain:` |

Two things to know:

- `delete` needs the `path` and `domain` the cookie was set with, or the browser keeps it.
- `cookies.clear` deletes every cookie the request sent, the session included, and those other scripts on your domain set. To sign someone out, use `session.clear`.

## Links that can't be forged

To send a value out and trust it when it comes back, as in a password-reset link, sign it. Create the signer once, when the app starts:

```crystal [src/app.cr]
module Blog
  RESET_LINKS = Runcobo::MessageVerifier.new(ENV["SESSION_SECRET"])
end
```

```crystal
token = Blog::RESET_LINKS.generate(user.id.to_s, purpose: "password_reset", expires_in: 30.minutes)

if user_id = Blog::RESET_LINKS.verify?(input.token, purpose: "password_reset")
  # this app made the token, for this purpose, and it hasn't expired
end
```

`verify?` returns `nil` for a token that was changed, has expired or was made for another purpose. `verify` raises `Runcobo::InvalidMessage` instead.

| | The visitor can read it | The visitor can change it |
| --- | --- | --- |
| `Runcobo::MessageVerifier`, with `generate` and `verify?` | Yes | No |
| `Runcobo::MessageEncryptor`, with `encrypt` and `decrypt?` | No | No |

Values are strings, so store structured data as JSON. Without `expires_in:`, a token never expires.

A token can't be taken back before it expires. To make a reset link work only once, include something that changes when it's used, such as the user's `updated_at`, and compare it.

## Encrypted cookies outside an action

A [handler](/guide/server#write-a-handler) has no `cookies`. Declare the cookie once, and use it anywhere you have the context:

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

## Secrets

A secret is at least 32 bytes of random data. Make one for production with:

```sh
crystal eval 'puts Random::Secure.urlsafe_base64(48)'
```

To replace a secret for signed links or an `EncryptedCookie` without breaking the ones already out, pass the previous ones: `old_secrets: [ENV["OLD_SESSION_SECRET"]]`. New values use the new secret, and old ones keep working until you remove it.

`session` and `cookies.encrypted` have no such option. Changing `SESSION_SECRET` signs everyone out.
