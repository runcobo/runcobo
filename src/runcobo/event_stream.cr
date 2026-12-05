require "http/server"

module Runcobo
  # A server-sent events connection to one client, yielded by `Action#stream`.
  #
  # ```
  # stream do |events|
  #   events.send "connected", event: "hello"
  #   while events.wait(5.seconds)
  #     events.send Time.utc.to_rfc3339, event: "tick"
  #   end
  # end
  # ```
  #
  # The stream closes when the client disconnects, when the server shuts down,
  # or when the block returns. After that, `send` does nothing and returns false.
  class EventStream
    @closed = false
    @on_close = [] of ->
    @mutex = Mutex.new
    @closed_signal = Channel(Nil).new

    def initialize(@response : HTTP::Server::Response)
    end

    # Sends one event. Multi-line data is split into several `data:` lines.
    # Returns false when the stream is closed.
    def send(data : String, *, event : String? = nil, id : String? = nil, retry : Time::Span? = nil) : Bool
      check_field("event", event)
      check_field("id", id)
      message = String.build do |io|
        io << "event: " << event << '\n' if event
        io << "id: " << id << '\n' if id
        io << "retry: " << retry.total_milliseconds.to_i64 << '\n' if retry
        data.split(/\r\n|\r|\n/).each { |line| io << "data: " << line << '\n' }
        io << '\n'
      end
      write(message)
    end

    # Sends a comment line, which clients ignore. Used as a heartbeat.
    def comment(text : String = "") : Bool
      check_field("comment", text)
      write(": #{text}\n\n")
    end

    def closed? : Bool
      @closed
    end

    # Waits up to `span`, returning early when the stream closes.
    # Returns true while the stream is still open, so it can drive a loop.
    def wait(span : Time::Span) : Bool
      return false if closed?
      select
      when @closed_signal.receive?
      when timeout(span)
      end
      !closed?
    end

    # Runs the block when the stream closes, for example to unsubscribe from a
    # channel. Runs it immediately if the stream is already closed.
    def on_close(&block : ->) : Nil
      run_now = @mutex.synchronize do
        @on_close << block unless @closed
        @closed
      end
      block.call if run_now
    end

    # Closes the stream. Further sends are ignored; the response ends when the
    # `stream` block returns.
    def close : Nil
      callbacks = @mutex.synchronize do
        return if @closed
        @closed = true
        @on_close.dup
      end
      @closed_signal.close
      callbacks.each &.call
    end

    private def write(text : String) : Bool
      written = @mutex.synchronize do
        next false if @closed
        @response.print(text)
        @response.flush
        true
      end
      written
    rescue IO::Error | HTTP::Server::ClientError
      # The client went away.
      close
      false
    end

    private def check_field(name : String, value : String?) : Nil
      if value && (value.includes?('\n') || value.includes?('\r'))
        raise ArgumentError.new("Server-sent event #{name} must not contain a line break")
      end
    end
  end
end
