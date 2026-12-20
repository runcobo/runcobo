require "json"
require "./encrypted_cookie"
require "./validation"

module Runcobo
  # Changes how `session` and `cookies.encrypted` work. Without a call they
  # use `SESSION_SECRET` and keep the session for 14 days.
  #
  # ```
  # Runcobo.session expires_in: 30.days
  # ```
  def self.session(*, secret : String? = nil, expires_in : Time::Span = 14.days, cookie_name : String = "_session") : Nil
    Sessions.configure(secret, expires_in, cookie_name)
  end

  # :nodoc:
  module Sessions
    @@secret : String? = nil
    @@expires_in : Time::Span = 14.days
    @@cookie_name = "_session"
    @@encryptor : MessageEncryptor? = nil
    @@cookie : EncryptedCookie? = nil

    def self.configure(secret : String?, expires_in : Time::Span, cookie_name : String) : Nil
      @@secret = secret
      @@expires_in = expires_in
      @@cookie_name = cookie_name
      @@encryptor = nil
      @@cookie = nil
    end

    # Derived once: making the keys is deliberately slow.
    def self.encryptor : MessageEncryptor
      @@encryptor ||= MessageEncryptor.new(@@secret || ENV["SESSION_SECRET"]? ||
                                           raise ArgumentError.new("Set SESSION_SECRET, or call Runcobo.session secret: ..., to use session or cookies.encrypted"))
    end

    def self.cookie : EncryptedCookie
      @@cookie ||= EncryptedCookie.new(@@cookie_name, encryptor: encryptor, expires_in: @@expires_in)
    end
  end

  # The visitor's session, as `session` in an action: a few values kept in one
  # encrypted cookie. It is read on first use, and written only when changed.
  #
  # ```
  # session.set :user_id, user.id
  # session.get?(:user_id, Int64) # => Int64?
  # session.get?(:locale)         # => String?
  # session.clear
  # ```
  #
  # On a request other than GET, HEAD or OPTIONS, the first use checks that the
  # browser sent it from this site (`Sec-Fetch-Site`, or `Origin` from older
  # browsers) and answers a cross-site request with a `403`.
  class Session
    alias Value = String | Int32 | Int64 | Float64 | Bool

    SAFE_METHODS = {"GET", "HEAD", "OPTIONS"}

    @data : Hash(String, JSON::Any)? = nil

    def initialize(@context : HTTP::Server::Context)
    end

    def get?(key : String | Symbol) : String?
      get?(key, String)
    end

    # The value under `key` as `type` (`String`, `Int32`, `Int64`, `Float64` or
    # `Bool`), or `nil` if it is missing or of another type.
    def get?(key : String | Symbol, type : T.class) : T? forall T
      value = data[key.to_s]?
      return nil unless value
      {% if T == String %}
        value.as_s?
      {% elsif T == Int64 %}
        value.as_i64?
      {% elsif T == Int32 %}
        value.as_i64?.try { |number| number.to_i32 if Int32::MIN <= number <= Int32::MAX }
      {% elsif T == Float64 %}
        value.as_f? || value.as_i64?.try(&.to_f)
      {% elsif T == Bool %}
        value.as_bool?
      {% else %}
        {% raise "Session values are String, Int32, Int64, Float64 or Bool, not #{T}" %}
      {% end %}
    end

    def get(key : String | Symbol) : String
      get(key, String)
    end

    def get(key : String | Symbol, type : T.class) : T forall T
      value = get?(key, type)
      value.nil? ? raise KeyError.new("Missing session value: #{key}") : value
    end

    def set(key : String | Symbol, value : Value) : Nil
      data[key.to_s] = JSON::Any.new(value.is_a?(Int32) ? value.to_i64 : value)
      save
    end

    def delete(key : String | Symbol) : Nil
      save if data.delete(key.to_s)
    end

    # Empties the session and deletes its cookie, as when signing out.
    def clear : Nil
      data.clear
      save
    end

    def empty? : Bool
      data.empty?
    end

    private def data : Hash(String, JSON::Any)
      @data ||= load
    end

    private def load : Hash(String, JSON::Any)
      check_origin
      json = Sessions.cookie.read?(@context)
      return {} of String => JSON::Any unless json
      JSON.parse(json).as_h? || {} of String => JSON::Any
    rescue JSON::ParseException
      {} of String => JSON::Any
    end

    private def save : Nil
      if data.empty?
        Sessions.cookie.delete(@context)
      else
        Sessions.cookie.write(@context, data.to_json)
      end
    end

    # Like Rails, trusts Sec-Fetch-Site, which every current browser sends;
    # without it, compares Origin with Host. Clients that send neither aren't
    # browsers, which are what cross-site request forgery abuses.
    private def check_origin : Nil
      request = @context.request
      return if SAFE_METHODS.includes?(request.method)
      allowed = case request.headers["Sec-Fetch-Site"]?.try(&.downcase)
                when "same-origin", "same-site"
                  true
                when nil
                  same_host?(request)
                else
                  false
                end
      raise Validation::RequestError.new("headers", :cross_site_request, 403) unless allowed
    end

    private def same_host?(request : HTTP::Request) : Bool
      origin = request.headers["Origin"]?
      return true unless origin
      uri = URI.parse(origin)
      host = uri.host
      return false unless host
      authority = uri.port ? "#{host}:#{uri.port}" : host
      authority == request.headers["Host"]?
    end
  end
end
