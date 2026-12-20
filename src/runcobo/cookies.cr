require "http/cookie"
require "./encrypted_cookie"
require "./session"

module Runcobo
  # The request's cookies, as `cookies` in an action. Nothing is parsed until
  # the first call, and only what you set is written to the response.
  #
  # ```
  # cookies.set :theme, "dark", expires_in: 365.days
  # cookies.get?(:theme) # => "dark", or nil
  # cookies.delete :theme
  # cookies.encrypted.set :cart, cart.id.to_s
  # ```
  class Cookies
    def initialize(@context : HTTP::Server::Context)
    end

    # The cookie's value, including one set earlier in this request, or `nil`.
    def get?(name : String | Symbol) : String?
      key = name.to_s
      if cookie = @context.response.cookies[key]?
        return cookie.expired? ? nil : cookie.value
      end
      @context.request.cookies[key]?.try(&.value)
    end

    def get(name : String | Symbol) : String
      get?(name) || raise KeyError.new("Missing cookie: #{name}")
    end

    # Sets a cookie. It is `HttpOnly` unless you pass `http_only: false` (for a
    # value that JavaScript reads), `Secure` over HTTPS, and `SameSite=Lax`.
    # Without `expires_in` it lasts until the browser closes.
    def set(name : String | Symbol, value : String, *, expires_in : Time::Span? = nil,
            path : String = "/", domain : String? = nil, http_only : Bool = true,
            same_site : HTTP::Cookie::SameSite = :lax) : Nil
      @context.response.cookies << HTTP::Cookie.new(name.to_s, value, path: path, domain: domain,
        secure: same_site.none? || @context.request.ssl?, http_only: http_only,
        samesite: same_site, max_age: expires_in)
    end

    # Tells the browser to remove the cookie. Pass the `path` and `domain` it
    # was set with, or the browser keeps it.
    def delete(name : String | Symbol, *, path : String = "/", domain : String? = nil) : Nil
      @context.response.cookies << HTTP::Cookie.new(name.to_s, "", path: path, domain: domain,
        secure: @context.request.ssl?, http_only: true, max_age: Time::Span.zero)
    end

    # Deletes every cookie the request sent, the session's included. Browsers
    # send only names and values, so cookies set with another `path` or
    # `domain` stay; delete those one by one.
    def clear : Nil
      @context.request.cookies.each { |cookie| delete(cookie.name) }
    end

    # Cookies whose values clients can neither read nor change, encrypted with
    # the session secret.
    def encrypted : EncryptedCookies
      EncryptedCookies.new(@context)
    end
  end

  # `cookies.encrypted`: the same calls as `cookies`, with values encrypted by
  # `MessageEncryptor` using `SESSION_SECRET`.
  struct EncryptedCookies
    def initialize(@context : HTTP::Server::Context)
    end

    def get?(name : String | Symbol) : String?
      cookie(name).read?(@context)
    end

    def get(name : String | Symbol) : String
      get?(name) || raise KeyError.new("Missing cookie: #{name}")
    end

    # Raises `ArgumentError` if the cookie would be over 4 KB.
    def set(name : String | Symbol, value : String, *, expires_in : Time::Span? = nil,
            path : String = "/", domain : String? = nil, same_site : HTTP::Cookie::SameSite = :lax) : Nil
      cookie(name, expires_in, path, domain, same_site).write(@context, value)
    end

    def delete(name : String | Symbol, *, path : String = "/", domain : String? = nil) : Nil
      cookie(name, nil, path, domain).delete(@context)
    end

    private def cookie(name, expires_in = nil, path = "/", domain = nil, same_site = HTTP::Cookie::SameSite::Lax)
      EncryptedCookie.new(name.to_s, encryptor: Sessions.encryptor, expires_in: expires_in,
        path: path, domain: domain, same_site: same_site)
    end
  end
end
