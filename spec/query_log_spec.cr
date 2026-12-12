require "./spec_helper"
require "log/spec"

record QueryLogFixtureEvent, query_name : String, duration : Time::Span, error : Exception?

class QueryLogFixtureHandler
  include HTTP::Handler
  property queries = [] of String
  property fail_request = false

  def call(context)
    queries.each { |name| Runcobo::QueryLog.record(QueryLogFixtureEvent.new(name, 2.milliseconds, nil)) }
    raise IO::Error.new("fixture failure") if fail_request
    context.response.print("ok")
  end
end

private def query_log_context(path = "/posts")
  HTTP::Server::Context.new(HTTP::Request.new("GET", path), HTTP::Server::Response.new(IO::Memory.new))
end

private def query_log_chain(fixture)
  HTTP::Server.build_middleware([Runcobo::LogHandler.new, fixture] of HTTP::Handler)
end

describe Runcobo::QueryLog do
  it "adds the query count and time to the request line" do
    fixture = QueryLogFixtureHandler.new
    fixture.queries = %w(GetPost ListComments)
    Log.capture("runcobo") do |logs|
      query_log_chain(fixture).call(query_log_context)
      logs.next(:info, /request_completed .*status=200 elapsed_ms=[\d.]+ queries=2 db_ms=4\.0$/)
      logs.empty
    end
  end

  it "leaves the request line unchanged when no query ran" do
    Log.capture("runcobo") do |logs|
      query_log_chain(QueryLogFixtureHandler.new).call(query_log_context)
      logs.next(:info, /request_completed .*elapsed_ms=[\d.]+$/)
    end
  end

  it "counts queries on failed requests" do
    fixture = QueryLogFixtureHandler.new
    fixture.queries = %w(GetPost)
    fixture.fail_request = true
    Log.capture("runcobo") do |logs|
      expect_raises(IO::Error) { query_log_chain(fixture).call(query_log_context) }
      logs.next(:error, /request_failed .*queries=1 db_ms=2\.0$/)
    end
  end

  it "logs each query at debug level under runcobo.query" do
    Log.capture("runcobo.query", :debug) do |logs|
      Runcobo::QueryLog.record("GetPost", 1.5.milliseconds)
      Runcobo::QueryLog.record("CreatePost", 3.milliseconds, IO::Error.new("boom"))
      logs.next(:debug, "query name=GetPost elapsed_ms=1.5")
      logs.next(:debug, "query_failed name=CreatePost elapsed_ms=3.0 error=IO::Error")
    end
  end

  it "warns about a query repeated in one request" do
    fixture = QueryLogFixtureHandler.new
    fixture.queries = ["GetPost"] + Array.new(10, "GetAuthor") + Array.new(3, "GetTag")
    Log.capture("runcobo.query", :warn) do |logs|
      query_log_chain(fixture).call(query_log_context("/posts?page=2"))
      logs.next(:warn, "repeated_query name=GetAuthor count=10 method=GET path=/posts")
      logs.empty
    end
  end

  it "turns the repeated-query warning off with a nil threshold" do
    fixture = QueryLogFixtureHandler.new
    fixture.queries = Array.new(20, "GetAuthor")
    Runcobo::QueryLog.repeat_threshold = nil
    begin
      Log.capture("runcobo.query", :warn) do |logs|
        query_log_chain(fixture).call(query_log_context)
        logs.empty
      end
    ensure
      Runcobo::QueryLog.repeat_threshold = 10
    end
  end

  it "keeps concurrent requests' counts apart" do
    results = Channel(Int32).new
    2.times do |index|
      spawn do
        Runcobo::QueryLog.track do |stats|
          (index + 1).times do
            Runcobo::QueryLog.record("GetPost", 1.millisecond)
            Fiber.yield
          end
          results.send(stats.count)
        end
      end
    end
    [results.receive, results.receive].sort.should eq([1, 2])
  end

  it "ignores queries outside a tracked request" do
    Runcobo::QueryLog.record("GetPost", 1.millisecond)
    Fiber.current.runcobo_query_stats.should be_nil
  end
end

module QueryLogFixtureStore
  record QueryEvent, query_name : String, duration : Time::Span, error : Exception?
  alias QueryObserver = Proc(QueryEvent, Nil)
end

describe "Runcobo::QueryLog.observer" do
  it "builds an observer for a generated store module" do
    observer : QueryLogFixtureStore::QueryObserver = Runcobo::QueryLog.observer(QueryLogFixtureStore)
    stats = Runcobo::QueryLog.track do |tracked|
      observer.call(QueryLogFixtureStore::QueryEvent.new("GetPost", 1.millisecond, nil))
      tracked
    end
    stats.counts_by_name.should eq({"GetPost" => 1})
  end
end
