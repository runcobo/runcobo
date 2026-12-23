module Runcobo
  # Maps exceptions raised in an action to responses, inherited like filters:
  #
  # ```
  # abstract class Blog::BaseAction < Runcobo::Action
  #   rescue_from Blog::Forbidden, with: forbidden
  #
  #   private def forbidden(error : Blog::Forbidden)
  #     render_json({error: "forbidden"}, status_code: 403)
  #   end
  # end
  # ```
  #
  # Handlers cover the before filters, the `call` block and the after filters.
  # The most recently declared matching handler wins, and a subclass's
  # handlers come before its parent's. The handler gets a reset response, as
  # `Runcobo::ErrorHandler` does. Exceptions without a handler, exceptions
  # raised after the response headers were sent and exceptions raised by a
  # handler reach `Runcobo::ErrorHandler`.
  module Rescuable
    macro rescue_from(*exceptions, **options)
      check_above_actions "rescue_from"
      {% raise "rescue_from needs at least one exception class" if exceptions.empty? %}
      {% handler = options[:with] %}
      {% raise "rescue_from needs a handler: rescue_from #{exceptions.splat}, with: method_name" unless handler %}
      {% for exception in exceptions %}
        {% if exception.is_a?(Path) && (type = exception.resolve?) %}
          {% if type == ::Exception.resolve %}
            {% raise "rescue_from Exception would hide every error from Runcobo::ErrorHandler; name the exceptions you expect" %}
          {% elsif !(type < ::Exception.resolve) %}
            {% raise "rescue_from #{exception}: #{exception} is not a subclass of Exception" %}
          {% end %}
        {% end %}
        {% RESCUE_HANDLERS << {exception, handler.id} %}
      {% end %}
    end

    macro included
      RESCUE_HANDLERS = [] of Crystal::Macros::TupleLiteral

      # Defined in every class so an inherited `call` uses the subclass's own handlers.
      protected def rescue_with_handler(error : Exception) : Bool
        call_rescue_handlers RESCUE_HANDLERS
      end

      macro inherited
        # :nodoc:
        RESCUE_HANDLERS = [] of Crystal::Macros::TupleLiteral
        inherit_rescue_handlers

        protected def rescue_with_handler(error : Exception) : Bool
          call_rescue_handlers RESCUE_HANDLERS
        end
      end
    end

    # A handler that answers 5xx, or renders nothing and leaves the reset 500,
    # is logged like an unhandled exception, so a server error is never silent.
    private def log_rescued_exception(error : Exception, handler : String) : Nil
      request = @context.request
      status = @context.response.status_code
      message = "rescued_exception request_id=#{request.request_id} method=#{request.method} path=#{request.path} handler=#{handler} status=#{status}"
      if status >= 500
        Runcobo::Log.error(exception: error) { message }
      else
        Runcobo::Log.debug { "#{message} error=#{error.class}" }
      end
    end

    # :nodoc:
    macro call_rescue_handlers(handlers)
      {% list = handlers.resolve %}
      {% for i in 0...list.size %}
        {% pair = list[list.size - 1 - i] %}
        if error.is_a?({{ pair[0] }})
          @context.response.runcobo_reset_after_error
          {{ pair[1] }}(error)
          log_rescued_exception(error, {{ pair[1].stringify }})
          return true
        end
      {% end %}
      false
    end

    # :nodoc:
    macro inherit_rescue_handlers
      \{% for v in @type.ancestors.first.constant(:RESCUE_HANDLERS) %}
        \{% RESCUE_HANDLERS << v %}
      \{% end %}
    end
  end
end
