require "http/cookie"
require "./messages"

module Runcobo
  # One encrypted cookie, declared once: its name, secret, lifetime and
  # attributes live here, and actions only read, write and delete it. The
  # value is encrypted with `MessageEncryptor`, so clients can neither read
  # nor change it.
  #
  # ```
  # module Blog
  #   SESSION_COOKIE = Runcobo::EncryptedCookie.new("session", secret: ENV["SESSION_SECRET"], expires_in: 14.days)
  # end
  #
  # Blog::SESSION_COOKIE.write(context, user.id.to_s) # sign in
  # Blog::SESSION_COOKIE.read?(context)               # => "42", or nil
  # Blog::SESSION_COOKIE.delete(context)              # sign out
  # ```
  #
  # The cookie is always `HttpOnly`, and `Secure` when the request came over
  # HTTPS (see `HTTP::Request#ssl?`, which follows trusted proxies). The
  # cookie's name is the encryption `purpose`, so a value can't be moved from
  # one cookie to another.
  class EncryptedCookie
    # Browsers drop cookies larger than this, without an error.
    MAX_BYTES = 4096

    getter name : String
    getter expires_in : Time::Span?
    getter path : String
    getter domain : String?
    getter same_site : HTTP::Cookie::SameSite

    # - `secret`, `old_secrets`: as for `MessageEncryptor`.
    # - `expires_in`: how long the cookie and the value inside it stay valid.
    #   `nil` makes a browser-session cookie whose value never expires.
    # - `path`, `domain`: where browsers send the cookie.
    # - `same_site`: `:lax` by default; `:none` always adds `Secure`.
    def self.new(name : String, *, secret : String, old_secrets : Enumerable(String) = [] of String,
                 expires_in : Time::Span? = nil, path : String = "/", domain : String? = nil,
                 same_site : HTTP::Cookie::SameSite = :lax)
      new(name, encryptor: MessageEncryptor.new(secret, old_secrets: old_secrets),
        expires_in: expires_in, path: path, domain: domain, same_site: same_site)
    end

    # Shares an encryptor between cookies, so its keys are derived once.
    def initialize(@name : String, *, @encryptor : MessageEncryptor,
                   @expires_in : Time::Span? = nil, @path : String = "/", @domain : String? = nil,
                   @same_site : HTTP::Cookie::SameSite = :lax)
      begin
        HTTP::Cookie.new(name, "", path: path, domain: domain)
      rescue error : IO::Error
        raise ArgumentError.new("Invalid cookie #{name.inspect}: #{error.message}")
      end
      if (span = expires_in) && span <= Time::Span.zero
        raise ArgumentError.new("expires_in must be positive")
      end
    end

    # The value in the request's cookie, or `nil` if there is none, or it was
    # changed, has expired or was made for another cookie.
    def read?(context : HTTP::Server::Context) : String?
      cookie = context.response.cookies[name]? || context.request.cookies[name]?
      @encryptor.decrypt?(cookie.value, purpose: name) if cookie && !cookie.value.empty?
    end

    # Sets the cookie to `value` on the response. Raises `ArgumentError` if the
    # cookie would be larger than browsers accept.
    def write(context : HTTP::Server::Context, value : String) : Nil
      token = @encryptor.encrypt(value, purpose: name, expires_in: expires_in)
      size = name.bytesize + 1 + token.bytesize
      if size > MAX_BYTES
        raise ArgumentError.new("Cookie #{name.inspect} would be #{size} bytes; browsers drop cookies over #{MAX_BYTES}")
      end
      context.response.cookies << build(context, token, expires_in)
    end

    # Tells the browser to remove the cookie, with the same path and domain it
    # was written with.
    def delete(context : HTTP::Server::Context) : Nil
      context.response.cookies << build(context, "", Time::Span.zero)
    end

    private def build(context : HTTP::Server::Context, value : String, max_age : Time::Span?) : HTTP::Cookie
      HTTP::Cookie.new(name, value, path: path, domain: domain,
        secure: same_site.none? || context.request.ssl?, http_only: true,
        samesite: same_site, max_age: max_age)
    end
  end
end
