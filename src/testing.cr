require "./runcobo"
require "http/web_socket"

# Helpers for specs that need a real server: event streams and WebSockets.
# Load them in `spec/spec_helper.cr` with `require "runcobo/testing"`.
module Runcobo::Testing
  # Raised when an expected event or message doesn't arrive in time.
  class Timeout < Exception
  end

  # Serves `handlers` on a random local port for the duration of the block,
  # yielding the base URL, then shuts the server down.
  #
  # ```
  # Runcobo::Testing.serve([Blog::RouteHandler.new(TEST_STORE)] of HTTP::Handler) do |url|
  #   HTTP::Client.get(url.resolve("/healthcheck")).status_code.should eq(200)
  # end
  # ```
  def self.serve(handlers : Array(HTTP::Handler), *, shutdown_timeout : Time::Span = 5.seconds, & : URI ->)
    server = Runcobo::Server.new(handlers)
    server.host = "127.0.0.1"
    server.port = 0
    server.shutdown_timeout = shutdown_timeout
    stopped = Channel(Nil).new(1)
    spawn do
      server.listen
    ensure
      stopped.send(nil)
    end
    until server.instance.listening?
      Fiber.yield
    end
    begin
      yield URI.parse("http://#{server.instance.addresses.first}/")
    ensure
      server.close
      stopped.receive
    end
  end

  # One server-sent event.
  record Event, data : String, event : String? = nil, id : String? = nil

  # Reads a `text/event-stream` response event by event.
  #
  # ```
  # events = Runcobo::Testing::EventSource.open(url.resolve("/notifications/stream"))
  # events.status_code.should eq(200)
  # events.receive.event.should eq("hello")
  # events.close
  # ```
  class EventSource
    getter status_code : Int32
    getter headers : HTTP::Headers
    @events = Channel(Event).new(64)

    def self.open(url : URI | String, headers : HTTP::Headers = HTTP::Headers.new, *, timeout : Time::Span = 5.seconds) : self
      uri = url.is_a?(URI) ? url : URI.parse(url)
      started = Channel(self | Exception).new(1)
      spawn do
        client = HTTP::Client.new(uri)
        headers = headers.dup
        headers["Accept"] ||= "text/event-stream"
        client.get(uri.request_target, headers) do |response|
          source = new(client, response)
          started.send(source)
          source.read(response.body_io)
        end
      rescue error
        started.send(error) rescue nil
      end
      select
      when result = started.receive
        raise result if result.is_a?(Exception)
        result
      when timeout(timeout)
        raise Timeout.new("No response from #{uri} within #{timeout}")
      end
    end

    protected def initialize(@client : HTTP::Client, response : HTTP::Client::Response)
      @status_code = response.status_code
      @headers = response.headers
    end

    # The next event, waiting up to `timeout` for it.
    def receive(timeout : Time::Span = 5.seconds) : Event
      select
      when event = @events.receive?
        event || raise Timeout.new("The event stream ended")
      when timeout(timeout)
        raise Timeout.new("No event within #{timeout}")
      end
    end

    # Whether the server ended the stream (after the events already received).
    def ended?(timeout : Time::Span = 5.seconds) : Bool
      select
      when event = @events.receive?
        raise "Expected the stream to end, got #{event.inspect}" if event
        true
      when timeout(timeout)
        false
      end
    end

    # Disconnects, as a browser does when the page closes.
    def close : Nil
      @client.close
    end

    protected def read(io : IO) : Nil
      data = [] of String
      event = id = nil
      while line = io.gets(chomp: true)
        if line.empty?
          @events.send(Event.new(data.join('\n'), event, id)) unless data.empty?
          data.clear
          event = id = nil
        elsif !line.starts_with?(':')
          field, _, value = line.partition(':')
          value = value.lchop(' ')
          case field
          when "data"  then data << value
          when "event" then event = value
          when "id"    then id = value
          end
        end
      end
    rescue IO::Error
      # Closed by `close` or by the server.
    ensure
      @events.close
    end
  end

  # A WebSocket client that collects incoming messages, so a spec can wait for them.
  #
  # ```
  # socket = Runcobo::Testing::WebSocketClient.open(url.resolve("/chat"))
  # socket.send("hello")
  # socket.receive.should eq("hello")
  # socket.close
  # ```
  class WebSocketClient
    getter socket : HTTP::WebSocket
    getter close_code : HTTP::WebSocket::CloseCode?
    @messages = Channel(String).new(64)

    # Opens the connection. Raises `Socket::Error` when the server refuses the
    # handshake, for example with a 401 from a `before` filter.
    def self.open(url : URI | String, headers : HTTP::Headers = HTTP::Headers.new) : self
      uri = url.is_a?(URI) ? url : URI.parse(url)
      uri = uri.dup.tap { |copy| copy.scheme = uri.scheme == "https" ? "wss" : "ws" } if uri.scheme.in?("http", "https")
      new(HTTP::WebSocket.new(uri, headers))
    end

    protected def initialize(@socket : HTTP::WebSocket)
      @socket.on_message { |message| @messages.send(message) }
      @socket.on_close do |code, _|
        @close_code = code
        @messages.close
      end
      spawn do
        @socket.run
      ensure
        @messages.close
      end
    end

    def send(message : String) : Nil
      @socket.send(message)
    end

    # The next text message, waiting up to `timeout` for it.
    def receive(timeout : Time::Span = 5.seconds) : String
      select
      when message = @messages.receive?
        message || raise Timeout.new("The WebSocket closed (#{@close_code})")
      when timeout(timeout)
        raise Timeout.new("No message within #{timeout}")
      end
    end

    # Waits for the server to close the connection; returns its close code.
    def closed(timeout : Time::Span = 5.seconds) : HTTP::WebSocket::CloseCode?
      select
      when message = @messages.receive?
        raise "Expected the WebSocket to close, got #{message.inspect}" if message
        @close_code
      when timeout(timeout)
        raise Timeout.new("The WebSocket didn't close within #{timeout}")
      end
    end

    def close : Nil
      @socket.close
    end
  end
end
