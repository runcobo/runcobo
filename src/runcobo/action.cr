require "radix"
require "./validation"
require "./actions/router"
require "./actions/redirector"
require "./actions/render"
require "./actions/filters"
require "./actions/live"
require "./actions/rescuable"
require "./actions/rate_limit"
require "./actions/action_group"
require "./cookies"

module Runcobo
  abstract class Action
    LAYOUT = ""
    # Radix Tree for classes inheriated from `BaseAction`
    TREE = ::Radix::Tree(self.class).new
    # Route table
    ROUTES = [] of Runcobo::Route
    # Routes without a name, checked below: {class, URL, error message}
    # :nodoc:
    NAMELESS_ROUTES = [] of Crystal::Macros::TupleLiteral
    extend Runcobo::Router
    include Runcobo::Redirector
    include Runcobo::Render
    include Runcobo::Filters
    include Runcobo::Validation
    include Runcobo::Live
    include Runcobo::Rescuable
    include Runcobo::RateLimiting
    include Runcobo::ActionGroup

    # Replaced by an action's `call do`. A class that only holds actions, such as
    # `Posts`, keeps this one and never runs it, because it has no route.
    # :nodoc:
    def call
      raise "#{self.class} has no call"
    end

    # A route without a name needs a `call` in its class, or in one it inherits from.
    macro finished
      {% for route in NAMELESS_ROUTES %}
        {% classes = [route[0]] + route[0].ancestors.select { |type| type < @type } %}
        {% unless classes.any? { |type| type.methods.any? { |method| method.name.stringify == "call" } } %}
          {% route[1].raise route[2] %}
        {% end %}
      {% end %}
    end

    property context : HTTP::Server::Context
    property request : HTTP::Request

    # The request body as a string, read on first use within `max_request_body_size`
    # (a larger body is a `413`). Works in `before` filters, for example to check a
    # webhook signature. Multipart bodies are streamed to files instead, so it's nil.
    def raw_body : String?
      input = request.runcobo_input
      return nil if input.multipart?
      input.body(max_request_body_size)
    end

    def initialize(@context : HTTP::Server::Context)
      @request = @context.request
    end

    @session : Session? = nil
    @cookies : Cookies? = nil

    # The response, like `request`: set headers and the content type here, then
    # render as usual.
    #
    # ```
    # response.headers["ETag"] = etag
    # ```
    def response : HTTP::Server::Response
      @context.response
    end

    # The visitor's session; see `Runcobo::Session`. Nothing is read until the
    # first call, so actions that don't use it pay nothing.
    def session : Session
      @session ||= Session.new(@context)
    end

    # The request's cookies; see `Runcobo::Cookies`.
    def cookies : Cookies
      @cookies ||= Cookies.new(@context)
    end

    # Escapes a value for HTML. ECR's `<%= %>` prints values as they are, so write
    # `<%= h(post.title) %>` for anything that comes from a user.
    protected def h(value) : String
      HTML.escape(value.to_s)
    end

    macro call(&body)
      # :nodoc:
      def self.openapi_source_file : String?
        {{body.filename}}
      end

      def call
        %before = run_before_filters
        return @context if %before.is_a?(Runcobo::Filters::Byebye)
        %context = {{ yield }}
        run_after_filters
        %context
      rescue %validation_error : Runcobo::Validation::Failure
        {% if flag?(:runcobo_test) %}
          Runcobo::OpenAPI::Testing.framework_error(@request) if %validation_error.is_a?(Runcobo::Validation::RequestError)
        {% end %}
        render_validation_errors(%validation_error.issues, status_code: %validation_error.status_code)
      rescue %error : Exception
        raise %error if %error.is_a?(HTTP::Server::ClientError)
        raise %error if @context.response.closed? || @context.response.headers_sent?
        raise %error unless rescue_with_handler(%error)
        @context
      ensure
        @request.runcobo_input.cleanup_uploads
      end
    end
  end
end
