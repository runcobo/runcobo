require "http/server/handler"
require "../log"

module Runcobo
  # Turns unhandled exceptions into a response while headers can still change.
  #
  # The default response matches Crystal's plain `500 Internal Server Error`,
  # but keeps the `X-Request-Id` header set by `LogHandler`. Pass a block to
  # render an application-specific error body. The block receives a reset
  # response whose status is already 500.
  #
  # Exceptions raised after headers are sent, and client disconnects, are
  # re-raised so the server closes the interrupted connection.
  class ErrorHandler
    include HTTP::Handler

    alias Renderer = HTTP::Server::Context, Exception ->

    @renderer : Renderer?

    def initialize
      @renderer = nil
    end

    def initialize(&@renderer : Renderer)
    end

    def call(context)
      call_next(context)
    rescue error : HTTP::Server::ClientError
      raise error
    rescue error
      raise error unless recoverable?(context.response)
      begin
        render_error = render(context, error)
      rescue unrecoverable
        log_unhandled(context, error)
        raise unrecoverable
      end
      # Logged after rendering so the line carries the status the client gets.
      log_unhandled(context, error)
      if render_error
        Runcobo::Log.error(exception: render_error) { "error_renderer_failed request_id=#{context.request.request_id}" }
      end
      context
    end

    private def log_unhandled(context : HTTP::Server::Context, error : Exception) : Nil
      request = context.request
      Runcobo::Log.error(exception: error) do
        "unhandled_exception request_id=#{request.request_id} method=#{request.method} path=#{request.path} status=#{context.response.status_code}"
      end
    end

    # Returns the renderer's own exception when it failed and the default
    # response was sent instead.
    private def render(context : HTTP::Server::Context, error : Exception) : Exception?
      context.response.runcobo_reset_after_error
      render_error = nil
      if renderer = @renderer
        begin
          renderer.call(context, error)
          return nil
        rescue render_error
          raise render_error unless recoverable?(context.response)
          context.response.runcobo_reset_after_error
        end
      end
      context.response.content_type = "text/plain"
      context.response.print("500 Internal Server Error\n") unless context.request.method == "HEAD"
      render_error
    end

    private def recoverable?(response : HTTP::Server::Response) : Bool
      !response.closed? && !response.wrote_headers?
    end
  end
end
