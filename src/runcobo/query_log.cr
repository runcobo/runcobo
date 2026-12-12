require "log"

# Each request's query statistics live on the fiber that handles it, so
# concurrent requests never share a counter.
class Fiber
  # :nodoc:
  property runcobo_query_stats : Runcobo::QueryStats?
end

module Runcobo
  # Database queries recorded while one request is handled.
  class QueryStats
    getter count : Int32 = 0
    getter duration : Time::Span = Time::Span.zero
    getter counts_by_name : Hash(String, Int32) = Hash(String, Int32).new(0)

    def add(name : String, duration : Time::Span) : Nil
      @count += 1
      @duration += duration
      @counts_by_name[name] += 1
    end

    # Query names run at least `threshold` times, most frequent first.
    def repeated(threshold : Int32) : Array({String, Int32})
      counts_by_name.select { |_, times| times >= threshold }.to_a.sort_by! { |(name, times)| {-times, name} }
    end
  end

  # Records database queries: one `debug` line per query under the
  # `runcobo.query` source, and a count and total time on the request's
  # `request_completed` line. Wire it to crsql's query observer:
  #
  # ```
  # Blog::Store.open(ENV["DATABASE_URL"], observer: Runcobo::QueryLog.observer(Blog::Store)) do |store|
  #   Runcobo.start(handlers: [...])
  # end
  # ```
  module QueryLog
    Log = ::Log.for("runcobo.query")

    # A query run this many times in one request is logged as a warning: it
    # usually means a lookup inside a loop (N+1). `nil` turns the warning off.
    class_property repeat_threshold : Int32? = 10

    # A crsql query observer for the generated store module `store`.
    macro observer(store)
      ->(event : {{store}}::QueryEvent) { ::Runcobo::QueryLog.record(event) }
    end

    # Records a crsql `QueryEvent`, or any object with `query_name`, `duration`
    # and `error`.
    def self.record(event) : Nil
      record(event.query_name, event.duration, event.error)
    end

    def self.record(name : String, duration : Time::Span, error : Exception? = nil) : Nil
      Fiber.current.runcobo_query_stats.try &.add(name, duration)
      elapsed = duration.total_milliseconds.round(3)
      if error
        Log.debug { "query_failed name=#{name} elapsed_ms=#{elapsed} error=#{error.class.name}" }
      else
        Log.debug { "query name=#{name} elapsed_ms=#{elapsed}" }
      end
    end

    # Counts the queries recorded by the current fiber while the block runs.
    def self.track(& : QueryStats -> T) : T forall T
      fiber = Fiber.current
      previous = fiber.runcobo_query_stats
      stats = QueryStats.new
      fiber.runcobo_query_stats = stats
      begin
        yield stats
      ensure
        fiber.runcobo_query_stats = previous
      end
    end

    # ` queries=N db_ms=X` for a log line, or an empty string when nothing ran.
    def self.summary(stats : QueryStats) : String
      return "" if stats.count.zero?
      " queries=#{stats.count} db_ms=#{stats.duration.total_milliseconds.round(3)}"
    end

    # :nodoc:
    def self.warn_repeated(stats : QueryStats, method : String, path : String) : Nil
      threshold = repeat_threshold
      return unless threshold
      stats.repeated(threshold).each do |(name, times)|
        Log.warn { "repeated_query name=#{name} count=#{times} method=#{method} path=#{path}" }
      end
    end
  end
end
