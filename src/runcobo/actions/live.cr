require "http/web_socket"
require "../event_stream"

module Runcobo
  # Long-lived responses: server-sent events and WebSockets.
  #
  # Both run inside an action, after its `before` filters and `validate`, so
  # authentication and input checks work as for any other endpoint. Both are
  # closed when the server shuts down.
  module Live
    # The heartbeat comment sent on an idle event stream, which keeps proxies from
    # timing it out and detects clients that went away.
    DEFAULT_HEARTBEAT = 15.seconds

    # Responds with a `text/event-stream` and yields an `EventStream`. The
    # response ends when the block returns.
    #
    # ```
    # class Notifications::Stream < Blog::BaseAction
    #   get "/notifications/stream"
    #
    #   call do
    #     stream do |events|
    #       while events.wait(5.seconds)
    #         events.send "ping", event: "tick"
    #       end
    #     end
    #   end
    # end
    # ```
    def stream(*, heartbeat : Time::Span = DEFAULT_HEARTBEAT, & : EventStream ->) : HTTP::Server::Context
      response = context.response
      tracker = context.runcobo_tracker
      events = EventStream.new(response)
      live = tracker.try &.start_live { events.close }
      if tracker && live.nil?
        response.status_code = 503
        response.headers["Connection"] = "close"
        return context
      end

      response.status_code = 200
      response.content_type = "text/event-stream"
      response.headers["Cache-Control"] = "no-cache"
      response.headers["X-Accel-Buffering"] = "no" # nginx: don't buffer the stream
      events.comment                               # sends the headers now, so the client sees the stream open
      spawn do
        while events.wait(heartbeat)
          events.comment
        end
      end
      begin
        yield events
      ensure
        events.close
        live.try { |id| tracker.try &.finish_live(id) }
      end
      context
    end

    # Accepts a WebSocket on a route declared with `ws`, and calls the block with
    # the socket once the handshake is done. Register handlers with
    # `socket.on_message`, `on_binary` and `on_close`; Runcobo then reads frames
    # until the connection closes.
    #
    # ```
    # class Chat::Connect < Blog::BaseAction
    #   ws "/chat"
    #
    #   call do
    #     websocket do |socket|
    #       socket.on_message { |message| socket.send(message) }
    #     end
    #   end
    # end
    # ```
    def websocket(&block : HTTP::WebSocket ->) : HTTP::Server::Context
      request = context.request
      response = context.response
      unless Live.upgrade_request?(request)
        response.status_code = 426
        response.headers["Upgrade"] = "websocket"
        response.headers["Connection"] = "Upgrade"
        return context
      end
      unless request.headers["Sec-WebSocket-Version"]? == HTTP::WebSocket::Protocol::VERSION
        response.status_code = 426
        response.headers["Sec-WebSocket-Version"] = HTTP::WebSocket::Protocol::VERSION
        return context
      end
      unless (key = request.headers["Sec-WebSocket-Key"]?) && request.version == "HTTP/1.1"
        response.status_code = 400
        return context
      end

      tracker = context.runcobo_tracker
      path = request.path
      response.status_code = 101
      response.headers["Upgrade"] = "websocket"
      response.headers["Connection"] = "Upgrade"
      response.headers["Sec-WebSocket-Accept"] = HTTP::WebSocket::Protocol.key_challenge(key)
      response.upgrade do |io|
        socket = HTTP::WebSocket.new(io, sync_close: false)
        live = tracker.try &.start_live { socket.close(:going_away, "Server is shutting down") }
        if tracker && live.nil?
          socket.close(:going_away, "Server is shutting down")
        else
          begin
            block.call(socket)
            socket.run
          rescue error
            Runcobo::Log.error(exception: error) { "websocket_failed path=#{path}" }
            socket.close(:internal_server_error) rescue nil
          ensure
            live.try { |id| tracker.try &.finish_live(id) }
          end
        end
      end
      context
    end

    # Whether the request asks to switch to the WebSocket protocol.
    def self.upgrade_request?(request : HTTP::Request) : Bool
      return false unless request.method == "GET"
      return false unless upgrade = request.headers["Upgrade"]?
      upgrade.compare("websocket", case_insensitive: true) == 0 &&
        request.headers.includes_word?("Connection", "Upgrade")
    end
  end
end
