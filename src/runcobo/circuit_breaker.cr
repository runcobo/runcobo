module Runcobo
  # Stops calling a failing service for a while. After `failures` errors in a
  # row it opens: calls raise `Open` at once, without running the block. Once
  # `cool_down` has passed it lets one call through to try the service again;
  # success closes it, another error opens it for another `cool_down`.
  #
  # ```
  # PAYMENTS = Runcobo::CircuitBreaker.new("payments", failures: 5, cool_down: 30.seconds)
  # PAYMENTS.call { HTTP::Client.post(url, body: payload) }
  # ```
  #
  # State is kept in memory, so each process has its own.
  class CircuitBreaker
    # Raised instead of running the block while the breaker is open.
    class Open < Exception
      getter retry_after : Time::Span

      def initialize(name : String, @retry_after : Time::Span)
        super("Circuit breaker #{name} is open")
      end
    end

    getter name : String

    @errors = 0
    @opened_at : Time::Instant? = nil
    @trying = false
    @mutex = Mutex.new

    def initialize(@name : String, *, @failures : Int32 = 5, @cool_down : Time::Span = 30.seconds)
      raise ArgumentError.new("failures must be at least 1") if @failures < 1
    end

    # Runs the block unless the breaker is open; any exception counts as a failure.
    def call(&)
      enter
      begin
        result = yield
      rescue error
        failed
        raise error
      end
      succeeded
      result
    end

    # :closed, :open, or :half_open while a trial call is allowed or running.
    def state : Symbol
      @mutex.synchronize do
        opened_at = @opened_at
        if opened_at.nil?
          :closed
        elsif @trying || Time.instant - opened_at >= @cool_down
          :half_open
        else
          :open
        end
      end
    end

    def reset : Nil
      @mutex.synchronize do
        @errors = 0
        @opened_at = nil
        @trying = false
      end
    end

    private def enter : Nil
      @mutex.synchronize do
        opened_at = @opened_at
        return if opened_at.nil?
        waited = Time.instant - opened_at
        raise Open.new(@name, @cool_down - waited) if waited < @cool_down
        # One trial call at a time once the cool-down is over.
        raise Open.new(@name, Time::Span.zero) if @trying
        @trying = true
      end
    end

    private def failed : Nil
      @mutex.synchronize do
        @trying = false
        @errors += 1
        @opened_at = Time.instant if @opened_at || @errors >= @failures
      end
    end

    private def succeeded : Nil
      reset
    end
  end
end
