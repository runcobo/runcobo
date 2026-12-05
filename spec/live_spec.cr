require "./spec_helper"
require "../src/testing"

LIVE_CLOSED = Channel(Symbol).new(16)

class LiveTicks < BaseAction
  get "/live/ticks"

  call do
    stream do |events|
      events.send "first\nsecond", event: "hello", id: "1"
      3.times do |i|
        events.send i.to_s, event: "tick"
      end
    end
  end
end

class LiveQuiet < BaseAction
  get "/live/quiet"

  call do
    stream do |events|
      events.wait(1.minute)
    end
  end
end

class LiveForever < BaseAction
  get "/live/forever"

  call do
    stream(heartbeat: 20.milliseconds) do |events|
      events.on_close { LIVE_CLOSED.send(:stream) }
      events.send "ready"
      while events.wait(10.milliseconds)
      end
    end
  end
end

class LiveGuardedContract < RequestValidation::Contract
  schema do
    required :room, String, max_size: 8
  end
end

abstract class LiveGuardedAction < BaseAction
  before require_token

  private def require_token
    unless request.headers["Authorization"]? == "Bearer secret" || request.query_params["token"]? == "secret"
      render_plain "unauthorized", status_code: 401
      return byebye
    end
  end
end

class LiveGuardedStream < LiveGuardedAction
  get "/live/rooms/:room/events"

  call do
    input = validate(LiveGuardedContract)
    stream do |events|
      events.send input.room
    end
  end
end

class LiveEcho < LiveGuardedAction
  ws "/live/rooms/:room"

  call do
    input = validate(LiveGuardedContract)
    websocket do |socket|
      socket.send "joined #{input.room}"
      socket.on_message { |message| socket.send(message.upcase) }
      socket.on_close { LIVE_CLOSED.send(:websocket) }
    end
  end
end

class LivePlainGet < BaseAction
  get "/live/rooms/:room"

  call do
    render_plain "plain"
  end
end

private def live_handlers
  [Runcobo::RouteHandler.new, Runcobo::RouteNotFoundHandler.new] of HTTP::Handler
end

describe "server-sent events" do
  it "streams events with names, ids and multi-line data" do
    Runcobo::Testing.serve(live_handlers) do |url|
      events = Runcobo::Testing::EventSource.open(url.resolve("/live/ticks"))
      events.status_code.should eq(200)
      events.headers["Content-Type"].should eq("text/event-stream")
      events.headers["Cache-Control"].should eq("no-cache")

      hello = events.receive
      hello.event.should eq("hello")
      hello.id.should eq("1")
      hello.data.should eq("first\nsecond")
      3.times.map { events.receive.data }.to_a.should eq(["0", "1", "2"])
      events.ended?.should be_true
    end
  end

  it "sends the headers before the first event" do
    Runcobo::Testing.serve(live_handlers) do |url|
      events = Runcobo::Testing::EventSource.open(url.resolve("/live/quiet"), timeout: 1.second)
      events.status_code.should eq(200)
      events.close
    end
  end

  it "runs filters and validate before streaming" do
    Runcobo::Testing.serve(live_handlers) do |url|
      denied = Runcobo::Testing::EventSource.open(url.resolve("/live/rooms/lobby/events"))
      denied.status_code.should eq(401)
      denied.close

      invalid = Runcobo::Testing::EventSource.open(url.resolve("/live/rooms/far-too-long/events?token=secret"))
      invalid.status_code.should eq(422)
      invalid.close

      events = Runcobo::Testing::EventSource.open(url.resolve("/live/rooms/lobby/events?token=secret"))
      events.receive.data.should eq("lobby")
    end
  end

  it "notices a client that disconnects" do
    Runcobo::Testing.serve(live_handlers) do |url|
      events = Runcobo::Testing::EventSource.open(url.resolve("/live/forever"))
      events.receive.data.should eq("ready")
      events.close
      LIVE_CLOSED.receive.should eq(:stream)
    end
  end

  it "closes open streams when the server shuts down" do
    events = nil
    Runcobo::Testing.serve(live_handlers) do |url|
      events = Runcobo::Testing::EventSource.open(url.resolve("/live/forever"))
      events.receive.data.should eq("ready")
    end
    LIVE_CLOSED.receive.should eq(:stream)
    events.not_nil!.ended?.should be_true
  end

  it "writes valid frames when dispatched without a server" do
    io = IO::Memory.new
    response = HTTP::Server::Response.new(io)
    context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/live/ticks"), response)
    Runcobo::RouteHandler.new.call(context)
    response.close
    body = HTTP::Client::Response.from_io(io.rewind).body
    body.should start_with(": \n\nevent: hello\nid: 1\ndata: first\ndata: second\n\n")
  end

  it "rejects line breaks in event names" do
    stream = Runcobo::EventStream.new(HTTP::Server::Response.new(IO::Memory.new))
    expect_raises(ArgumentError, "must not contain a line break") { stream.send("x", event: "a\nb") }
  end
end

describe "WebSockets" do
  it "accepts a connection after filters and validate, and exchanges messages" do
    Runcobo::Testing.serve(live_handlers) do |url|
      socket = Runcobo::Testing::WebSocketClient.open(url.resolve("/live/rooms/lobby?token=secret"))
      socket.receive.should eq("joined lobby")
      socket.send("hi")
      socket.receive.should eq("HI")
      socket.close
      LIVE_CLOSED.receive.should eq(:websocket)
    end
  end

  it "refuses the handshake when a filter or validate fails" do
    Runcobo::Testing.serve(live_handlers) do |url|
      expect_raises(Socket::Error, "401") do
        Runcobo::Testing::WebSocketClient.open(url.resolve("/live/rooms/lobby"))
      end
      expect_raises(Socket::Error, "422") do
        Runcobo::Testing::WebSocketClient.open(url.resolve("/live/rooms/far-too-long?token=secret"))
      end
    end
  end

  it "routes plain GET requests and upgrade requests to their own actions" do
    Runcobo::Testing.serve(live_handlers) do |url|
      HTTP::Client.get(url.resolve("/live/rooms/lobby")).body.should eq("plain")
      Runcobo::Action::ROUTES.should contain(Runcobo::Route.new("WS", "/live/rooms/:room", "LiveEcho"))
    end
  end

  it "closes open connections with Going Away when the server shuts down" do
    socket = nil
    Runcobo::Testing.serve(live_handlers) do |url|
      socket = Runcobo::Testing::WebSocketClient.open(url.resolve("/live/rooms/lobby?token=secret"))
      socket.receive.should eq("joined lobby")
    end
    socket.not_nil!.closed.should eq(HTTP::WebSocket::CloseCode::GoingAway)
    LIVE_CLOSED.receive.should eq(:websocket)
  end
end
