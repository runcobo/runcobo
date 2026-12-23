module Runcobo
  # Limits how often a client may call an action, inherited like filters:
  #
  # ```
  # class Sessions::CreateSession < BaseAction
  #   post "/sessions"
  #   rate_limit to: 10, within: 1.minute
  #   rate_limit to: 100, within: 1.hour, by: request.headers["X-Api-Key"]?, name: "api_key"
  # end
  # ```
  #
  # `by` is evaluated in the action and defaults to the client's IP address; a
  # request for which it is nil isn't counted by that limit. A request over the
  # limit gets `rate_limited`, a `429` with `Retry-After`; override it to change
  # the response. Counts are kept in memory per process and action,
  # in fixed windows, so with several processes each one counts on its own.
  module RateLimiting
    macro rate_limit(to, within, by = nil, name = nil)
      check_above_actions "rate_limit"
      {% filter = "rate_limit_#{(name || "default").id}".id %}
      {% if BEFORE_FILTERS.includes?(filter) %}
        {% raise "rate_limit: #{@type} already has a limit named #{(name || "default").id}; give each one a different name:" %}
      {% end %}
      protected def {{filter}}
        %client = {{by || "request.remote_ip".id}}
        return if %client.nil?
        %key = "#{self.class.name}/{{(name || "default").id}}/#{%client}"
        if %retry_after = ::Runcobo::RateLimit.hit(%key, {{to}}, {{within}})
          {% if flag?(:runcobo_test) %}
            ::Runcobo::OpenAPI::Testing.framework_error(@request)
          {% end %}
          rate_limited(%retry_after)
          return byebye
        end
      end

      before {{filter}}
    end

    # The response to a request over a limit.
    protected def rate_limited(retry_after : Time::Span)
      @context.response.headers["Retry-After"] = retry_after.total_seconds.ceil.to_i.to_s
      render_plain "Too Many Requests", status_code: 429
    end
  end

  # :nodoc:
  module RateLimit
    @@windows = {} of String => {Int32, Time::Instant, Time::Span}
    @@mutex = Mutex.new

    # Counts a request for `key`. Returns how long to wait when the request is
    # over `limit` in the current window of `period`, and nil otherwise.
    def self.hit(key : String, limit : Int32, period : Time::Span) : Time::Span?
      now = Time.instant
      @@mutex.synchronize do
        prune(now) if @@windows.size > 10_000
        count, started, _ = @@windows[key]? || {0, now, period}
        count, started = {0, now} if now - started >= period
        count += 1
        @@windows[key] = {count, started, period}
        count > limit ? period - (now - started) : nil
      end
    end

    def self.reset : Nil
      @@mutex.synchronize { @@windows.clear }
    end

    private def self.prune(now : Time::Instant) : Nil
      @@windows.reject! { |_, (_, started, period)| now - started >= period }
    end
  end
end

# In specs, every example starts with no requests counted.
{% if @top_level.has_constant?("Spec") %}
  Spec.before_each { Runcobo::RateLimit.reset }
{% end %}
