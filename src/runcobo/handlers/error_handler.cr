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
      request = context.request
      Runcobo::Log.error(exception: error) do
        "unhandled_exception request_id=#{request.request_id} method=#{request.method} path=#{request.path} status=500"
      end
      render(context, error)
      context
    end

    private def render(context : HTTP::Server::Context, error : Exception) : Nil
      reset(context.response)
      if renderer = @renderer
        begin
          renderer.call(context, error)
          return
        rescue render_error
          raise render_error unless recoverable?(context.response)
          Runcobo::Log.error(exception: render_error) { "error_renderer_failed request_id=#{context.request.request_id}" }
          reset(context.response)
        end
      end
      context.response.content_type = "text/plain"
      context.response.print("500 Internal Server Error\n") unless context.request.method == "HEAD"
    end

    private def recoverable?(response : HTTP::Server::Response) : Bool
      !response.closed? && !response.wrote_headers?
    end

    # Discards headers and buffered output from the failed handler, but keeps
    # the request ID so the client can correlate the failure with logs, and
    # CORS headers so a browser can read the error instead of reporting a CORS
    # failure.
    private def reset(response : HTTP::Server::Response) : Nil
      kept = response.headers.select { |name, _| kept_header?(name) }
      response.reset
      kept.each { |(name, values)| response.headers[name] = values }
      response.status = :internal_server_error
    end

    private def kept_header?(name : String) : Bool
      name.compare("X-Request-Id", case_insensitive: true).zero? ||
        name.compare("Vary", case_insensitive: true).zero? ||
        name.downcase.starts_with?("access-control-")
    end
  end
end
