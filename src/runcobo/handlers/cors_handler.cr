require "http/server/handler"

module Runcobo
  # Answers CORS (Cross-Origin Resource Sharing) requests from the origins you
  # list, so browser front ends on those origins can call the application.
  #
  # Put it right after `LogHandler`, before `ErrorHandler`, so error responses
  # carry the headers too:
  #
  # ```
  # Runcobo.start(handlers: [
  #   Runcobo::LogHandler.new,
  #   Runcobo::CORSHandler.new(origins: ["https://app.example.com"]),
  #   Runcobo::ErrorHandler.new,
  #   Runcobo::RouteHandler.new,
  #   Runcobo::RouteNotFoundHandler.new,
  # ] of HTTP::Handler)
  # ```
  #
  # A preflight request (`OPTIONS` with `Access-Control-Request-Method`) is
  # answered here with `204`, or `403` for an origin that isn't allowed; it
  # never reaches the routes. Other requests always continue to the routes:
  # an allowed origin gets `Access-Control-Allow-Origin`, any other gets no
  # CORS headers, so the browser keeps the response from the page.
  class CORSHandler
    include HTTP::Handler

    alias Origin = String | Regex

    DEFAULT_METHODS = %w(GET HEAD POST PUT PATCH DELETE)
    DEFAULT_HEADERS = %w(Accept Authorization Content-Type)

    getter origins : Array(Origin)
    getter methods : Array(String)
    getter headers : Array(String)
    getter expose_headers : Array(String)
    getter? credentials : Bool
    getter max_age : Time::Span?

    # - `origins`: exact origins such as `"https://app.example.com"` (scheme,
    #   host and port, no path or trailing slash), regular expressions matched
    #   against the whole origin, or `"*"` for any origin.
    # - `methods`, `headers`: what preflight allows. `headers` are request
    #   headers beyond the ones browsers always allow.
    # - `expose_headers`: response headers scripts may read besides the basic
    #   ones (`X-Request-Id` by default).
    # - `credentials`: let the browser send cookies and HTTP authentication.
    #   Not allowed together with `"*"`.
    # - `max_age`: how long browsers may cache a preflight answer.
    def initialize(*, origins : Enumerable(Origin),
                   methods : Enumerable(String) = DEFAULT_METHODS,
                   headers : Enumerable(String) = DEFAULT_HEADERS,
                   expose_headers : Enumerable(String) = %w(X-Request-Id),
                   @credentials : Bool = false,
                   @max_age : Time::Span? = 2.hours)
      @origins = origins.map(&.as(Origin)).to_a
      @methods = methods.map(&.upcase).to_a
      @headers = headers.to_a
      @expose_headers = expose_headers.to_a
      validate!
    end

    def call(context)
      request = context.request
      response = context.response
      origin = request.headers["Origin"]?
      return call_next(context) unless origin

      if preflight?(request)
        add_vary(response, "Origin", "Access-Control-Request-Method", "Access-Control-Request-Headers")
        if allowed?(origin)
          allow_origin(response, origin)
          response.headers["Access-Control-Allow-Methods"] = methods.join(", ")
          response.headers["Access-Control-Allow-Headers"] = headers.join(", ") unless headers.empty?
          response.headers["Access-Control-Max-Age"] = max_age.not_nil!.total_seconds.to_i.to_s if max_age
          response.status = :no_content
        else
          response.status = :forbidden
        end
        return
      end

      add_vary(response, "Origin") unless any_origin?
      if allowed?(origin)
        allow_origin(response, origin)
        response.headers["Access-Control-Expose-Headers"] = expose_headers.join(", ") unless expose_headers.empty?
      end
      call_next(context)
    end

    # Whether `origin` is one of the allowed origins.
    def allowed?(origin : String) : Bool
      origins.any? do |allowed|
        case allowed
        in String then allowed == "*" || allowed == origin
        in Regex  then allowed.matches?(origin, options: Regex::MatchOptions::ANCHORED | Regex::MatchOptions::ENDANCHORED)
        end
      end
    end

    private def preflight?(request : HTTP::Request) : Bool
      request.method == "OPTIONS" && request.headers.has_key?("Access-Control-Request-Method")
    end

    private def any_origin? : Bool
      origins.includes?("*")
    end

    private def allow_origin(response : HTTP::Server::Response, origin : String) : Nil
      response.headers["Access-Control-Allow-Origin"] = any_origin? ? "*" : origin
      response.headers["Access-Control-Allow-Credentials"] = "true" if credentials?
    end

    private def add_vary(response : HTTP::Server::Response, *names : String) : Nil
      existing = response.headers["Vary"]?.try(&.split(',').map(&.strip).reject(&.empty?)) || [] of String
      names.each { |name| existing << name unless existing.any?(&.compare(name, case_insensitive: true).zero?) }
      response.headers["Vary"] = existing.join(", ")
    end

    private def validate! : Nil
      raise ArgumentError.new("CORSHandler needs at least one origin") if origins.empty?
      if credentials? && any_origin?
        raise ArgumentError.new(%(CORSHandler can't allow credentials for any origin ("*"); list the origins))
      end
      if (span = max_age) && span < Time::Span.zero
        raise ArgumentError.new("max_age must not be negative")
      end
      origins.each do |origin|
        next unless origin.is_a?(String) && origin != "*"
        uri = URI.parse(origin)
        unless uri.scheme && uri.host && uri.path.empty? && uri.query.nil? && uri.fragment.nil? && uri.user.nil?
          raise ArgumentError.new(%(CORS origin #{origin.inspect} must be a scheme and host, such as "https://app.example.com", with no path or trailing slash))
        end
      end
    end
  end
end
