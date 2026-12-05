require "http/server"

module Runcobo
  # Stop admission before closing listeners, then wait for admitted requests.
  #
  # The tracker wraps every handler, so it also releases request-owned uploads
  # when a middleware parses a body and ends the request before an action runs.
  class RequestTracker
    include HTTP::Handler

    # Like Go's net/http, read up to this many unread request body bytes after
    # a handler responds early. Clients that send the whole body before reading
    # the response otherwise see a connection reset instead of the response.
    UNREAD_BODY_LIMIT = 256 * 1024
    @active = 0
    @stopping = false
    @waiting = false
    @mutex = Mutex.new
    @idle = Channel(Nil).new(1)
    @live = {} of UInt64 => Proc(Nil)
    @next_live = 0_u64

    def call(context)
      admitted = @mutex.synchronize do
        unless @stopping
          @active += 1
          true
        end
      end
      unless admitted
        context.response.status_code = 503
        context.response.headers["Connection"] = "close"
        discard_unread_body(context)
        return
      end
      begin
        context.runcobo_tracker = self
        call_next(context)
      ensure
        context.request.runcobo_input?.try(&.cleanup_uploads)
        discard_unread_body(context)
        notify = @mutex.synchronize do
          @active -= 1
          @active == 0 && @waiting
        end
        @idle.send(nil) if notify
      end
    end

    # Reads a bounded amount of a body the handlers left unread, so the client
    # can receive the response and the connection can be reused. Larger bodies
    # mark the response `Connection: close` while headers can still change.
    private def discard_unread_body(context : HTTP::Server::Context) : Nil
      body = context.request.body
      return unless body.is_a?(HTTP::FixedLengthContent) || body.is_a?(HTTP::ChunkedContent)
      buffer = Bytes.new(8192)
      remaining = UNREAD_BODY_LIMIT
      while remaining > 0
        count = body.read(buffer[0, Math.min(buffer.size, remaining)])
        return if count == 0
        remaining -= count
      end
      return if body.read(buffer[0, 1]) == 0
      response = context.response
      response.headers["Connection"] = "close" unless response.wrote_headers?
    rescue IO::Error
      # The server closes connections whose body could not be read.
    end

    # Registers a long-lived connection — an event stream or a WebSocket — and the
    # block that asks it to finish when the server stops. It counts as an active
    # request until `finish_live`, so shutdown waits for it like any other.
    # Returns nil when the server is already stopping.
    def start_live(&close : ->) : UInt64?
      @mutex.synchronize do
        return nil if @stopping
        @active += 1
        @next_live += 1
        @live[@next_live] = close
        @next_live
      end
    end

    def finish_live(id : UInt64) : Nil
      notify = @mutex.synchronize do
        return unless @live.delete(id)
        @active -= 1
        @active == 0 && @waiting
      end
      @idle.send(nil) if notify
    end

    # Stops admitting requests and asks every live connection to finish.
    def stop : Nil
      closers = @mutex.synchronize do
        @stopping = true
        @live.values
      end
      closers.each do |close|
        close.call
      rescue error
        Runcobo::Log.warn(exception: error) { "live_connection_close_failed" }
      end
    end

    def drain(timeout : Time::Span) : Nil
      waiting = @mutex.synchronize do
        @waiting = @active > 0
      end
      return unless waiting
      select
      when @idle.receive
      when timeout(timeout)
        count = @mutex.synchronize { @active }
        Runcobo::Log.warn { "shutdown_timed_out active_requests=#{count}" }
      end
    end
  end
end
