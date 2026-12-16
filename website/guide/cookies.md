---
description: Keep a session in an encrypted cookie, and sign or encrypt values you hand to clients — password-reset links, signed URLs, invitations — with MessageVerifier and MessageEncryptor.
---

# Cookies & Signed Messages

Runcobo has no session store. To remember a signed-in user, keep their ID in an [encrypted cookie](#encrypted-cookies). To hand any other value to a client and trust it when it comes back, [sign or encrypt it](#signed-and-encrypted-messages). Both use a secret from the environment.

For plain cookies, read `context.request.cookies` and write `context.response.cookies` ([Responses](/guide/responses#headers-cookies-and-status)). If you authenticate HTML forms with a cookie, also protect them against CSRF — see [Security](/guide/security#csrf-and-cookies).

The examples assume an app with users, such as the blog with sign-in added.

## Encrypted cookies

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
- **`old_secrets:`** rotates the secret, as for [`MessageEncryptor`](#rotating-a-secret).

Wrap it in your base action once, so actions read like the domain:

```crystal [src/actions/base_action.cr]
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

A token can be revoked only by expiring or by rotating the secret. To make a password-reset link stop working once it's used, put something that changes into the value — the user's `updated_at`, say — and compare it when the token comes back.

## Secrets

Secrets must be at least 32 bytes of random data. `cobo dev` generates one for development with [`secret_environment`](/cli/configuration); generate a production one with:

```sh
crystal eval 'puts Random::Secure.urlsafe_base64(48)'
```

### Rotating a secret

Pass the previous secrets as `old_secrets: [ENV["OLD_SESSION_SECRET"]]`: new tokens and cookies use the new secret, and old ones keep working until you remove the old secret.
