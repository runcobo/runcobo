require "./spec_helper"
require "log/spec"

class LifecycleFailingHandler
  include HTTP::Handler
  property before_failure : HTTP::Server::Response -> = ->(_response : HTTP::Server::Response) { }
  property calls = 0

  def call(context)
    @calls += 1
    if context.request.path == "/ok"
      context.response.print("ok")
      return
    end
    before_failure.call(context.response)
    raise ArgumentError.new("boom")
  end
end

class LifecycleUploadGate
  include HTTP::Handler
  getter paths = [] of String

  def call(context)
    file = context.request.runcobo_input.upload("file")
    @paths << file.file.path
    context.response.status_code = 401
    context.response.print("denied")
  end
end

private def lifecycle_context(method = "GET", path = "/failed", headers = HTTP::Headers.new, body : String? = nil)
  request = HTTP::Request.new(method, path, headers, body)
  output = IO::Memory.new
  {HTTP::Server::Context.new(request, HTTP::Server::Response.new(output)), output}
end

private def lifecycle_response(output : IO::Memory) : HTTP::Client::Response
  HTTP::Client::Response.from_io(IO::Memory.new(output.to_s))
end

private def multipart_upload(content : String) : {HTTP::Headers, String}
  io = IO::Memory.new
  form = HTTP::FormData::Builder.new(io)
  form.file("file", IO::Memory.new(content), HTTP::FormData::FileMetadata.new(filename: "note.txt"))
  form.finish
  {HTTP::Headers{"Content-Type" => form.content_type}, io.to_s}
end

describe Runcobo::ErrorHandler do
  it "returns 500 with the request ID and logs the exception once" do
    context, output = lifecycle_context(headers: HTTP::Headers{"X-Request-Id" => "trace-500"})
    chain = HTTP::Server.build_middleware([Runcobo::LogHandler.new, Runcobo::ErrorHandler.new, LifecycleFailingHandler.new] of HTTP::Handler)
    Log.capture("runcobo") do |logs|
      chain.call(context)
      context.response.close
      logs.next(:error, /unhandled_exception request_id=trace-500 method=GET path=\/failed status=500/)
      logs.entry.exception.should be_a(ArgumentError)
      logs.next(:info, /request_completed request_id=trace-500 .*status=500/)
      logs.empty
    end
    response = lifecycle_response(output)
    response.status_code.should eq(500)
    response.headers["X-Request-Id"].should eq("trace-500")
    response.content_type.should eq("text/plain")
    response.body.should eq("500 Internal Server Error\n")
  end

  it "discards headers and buffered output written before the failure" do
    context, output = lifecycle_context
    failing = LifecycleFailingHandler.new
    failing.before_failure = ->(response : HTTP::Server::Response) do
      response.headers["Set-Cookie"] = "session=leaked"
      response.content_type = "application/json"
      response.print(%({"partial":))
      nil
    end
    chain = HTTP::Server.build_middleware([Runcobo::ErrorHandler.new, failing] of HTTP::Handler)
    Log.capture("runcobo") { chain.call(context) }
    context.response.close
    response = lifecycle_response(output)
    response.status_code.should eq(500)
    response.headers["Set-Cookie"]?.should be_nil
    response.body.should eq("500 Internal Server Error\n")
  end

  it "lets applications render a consistent error body" do
    context, output = lifecycle_context(headers: HTTP::Headers{"X-Request-Id" => "trace-json"})
    errors = Runcobo::ErrorHandler.new do |ctx, error|
      ctx.response.content_type = "application/json"
      ctx.response.print({error: "internal_error", type: error.class.name, request_id: ctx.request.request_id}.to_json)
    end
    chain = HTTP::Server.build_middleware([Runcobo::LogHandler.new, errors, LifecycleFailingHandler.new] of HTTP::Handler)
    Log.capture("runcobo") { chain.call(context) }
    context.response.close
    response = lifecycle_response(output)
    response.status_code.should eq(500)
    response.headers["X-Request-Id"].should eq("trace-json")
    JSON.parse(response.body).should eq(JSON.parse(%({"error":"internal_error","type":"ArgumentError","request_id":"trace-json"})))
  end

  it "falls back to the default response when the renderer fails" do
    context, output = lifecycle_context
    errors = Runcobo::ErrorHandler.new do |ctx, _error|
      ctx.response.headers["X-Partial"] = "1"
      raise "renderer broke"
    end
    chain = HTTP::Server.build_middleware([errors, LifecycleFailingHandler.new] of HTTP::Handler)
    Log.capture("runcobo") do |logs|
      chain.call(context)
      logs.next(:error, /unhandled_exception/)
      logs.next(:error, /error_renderer_failed/)
      logs.entry.exception.try(&.message).should eq("renderer broke")
      logs.empty
    end
    context.response.close
    response = lifecycle_response(output)
    response.status_code.should eq(500)
    response.headers["X-Partial"]?.should be_nil
    response.body.should eq("500 Internal Server Error\n")
  end

  it "re-raises when headers were already sent" do
    context, _output = lifecycle_context
    failing = LifecycleFailingHandler.new
    failing.before_failure = ->(response : HTTP::Server::Response) do
      response.print("streamed")
      response.flush
      nil
    end
    chain = HTTP::Server.build_middleware([Runcobo::ErrorHandler.new, failing] of HTTP::Handler)
    Log.capture("runcobo") do |logs|
      expect_raises(ArgumentError, "boom") { chain.call(context) }
      logs.empty
    end
  end

  it "re-raises client disconnects without logging an application error" do
    context, _output = lifecycle_context
    disconnect = LifecycleFailingHandler.new
    disconnect.before_failure = ->(_response : HTTP::Server::Response) { raise HTTP::Server::ClientError.new("client went away") }
    chain = HTTP::Server.build_middleware([Runcobo::ErrorHandler.new, disconnect] of HTTP::Handler)
    Log.capture("runcobo") do |logs|
      expect_raises(HTTP::Server::ClientError) { chain.call(context) }
      logs.empty
    end
  end

  it "omits the default body for HEAD requests" do
    context, output = lifecycle_context("HEAD")
    chain = HTTP::Server.build_middleware([Runcobo::ErrorHandler.new, LifecycleFailingHandler.new] of HTTP::Handler)
    Log.capture("runcobo") { chain.call(context) }
    context.response.close
    output.to_s.should start_with("HTTP/1.1 500 Internal Server Error")
    output.to_s.should end_with("\r\n\r\n")
  end

  it "is part of the default handlers" do
    Runcobo::Server.default_handlers.any?(Runcobo::ErrorHandler).should be_true
  end
end

describe "request-owned uploads" do
  it "are removed when a middleware ends the request before an action runs" do
    headers, body = multipart_upload("secret contents")
    context, output = lifecycle_context("POST", "/files", headers, body)
    gate = LifecycleUploadGate.new
    chain = HTTP::Server.build_middleware([Runcobo::RequestTracker.new, gate] of HTTP::Handler)
    chain.call(context)
    context.response.close
    lifecycle_response(output).status_code.should eq(401)
    gate.paths.size.should eq(1)
    File.exists?(gate.paths.first).should be_false
  end

  it "does not parse requests that no handler read" do
    headers, body = multipart_upload("unused")
    context, _output = lifecycle_context("POST", "/files", headers, body)
    chain = HTTP::Server.build_middleware([Runcobo::RequestTracker.new, LifecycleFailingHandler.new] of HTTP::Handler)
    context.request.path = "/ok"
    chain.call(context)
    context.request.runcobo_input?.should be_nil
  end
end

describe "unhandled errors over HTTP" do
  it "keeps the request ID, logs once and keeps the connection usable" do
    failing = LifecycleFailingHandler.new
    server = Runcobo::Server.new([Runcobo::LogHandler.new, Runcobo::ErrorHandler.new, failing] of HTTP::Handler)
    server.host = "127.0.0.1"
    server.port = 0
    done = Channel(Nil).new(1)
    Log.capture do |logs|
      spawn do
        server.listen
        done.send(nil)
      end
      until server.instance.listening?
        Fiber.yield
      end
      address = server.instance.addresses.first.as(Socket::IPAddress)
      client = HTTP::Client.new(address.address, address.port)
      failed = client.get("/failed", headers: HTTP::Headers{"X-Request-Id" => "trace-http"})
      failed.status_code.should eq(500)
      failed.headers["X-Request-Id"].should eq("trace-http")
      failed.body.should eq("500 Internal Server Error\n")
      client.get("/ok").body.should eq("ok")
      client.close
      server.close
      done.receive
      errors = logs.@entries.select(&.severity.error?)
      errors.size.should eq(1)
      errors.first.message.should contain("unhandled_exception request_id=trace-http")
    end
  end
end

class LifecycleEarlyRejectHandler
  include HTTP::Handler

  def call(context)
    context.response.status_code = 401
    context.response.print("denied")
  end
end

private def raw_post(size : Int32, chunked : Bool) : HTTP::Request
  body = "x" * size
  raw = String.build do |io|
    io << "POST /files HTTP/1.1\r\nHost: example\r\n"
    if chunked
      io << "Transfer-Encoding: chunked\r\n\r\n" << size.to_s(16) << "\r\n" << body << "\r\n0\r\n\r\n"
    else
      io << "Content-Length: " << size << "\r\n\r\n" << body
    end
  end
  HTTP::Request.from_io(IO::Memory.new(raw)).as(HTTP::Request)
end

describe "unread request bodies" do
  it "are consumed after an early response so the connection stays usable" do
    [false, true].each do |chunked|
      request = raw_post(100_000, chunked)
      context = HTTP::Server::Context.new(request, HTTP::Server::Response.new(IO::Memory.new))
      HTTP::Server.build_middleware([Runcobo::RequestTracker.new, LifecycleEarlyRejectHandler.new] of HTTP::Handler).call(context)
      request.body.not_nil!.read(Bytes.new(1)).should eq(0)
      context.response.headers["Connection"]?.should be_nil
    end
  end

  it "close the connection when more than the limit remains" do
    [false, true].each do |chunked|
      request = raw_post(Runcobo::RequestTracker::UNREAD_BODY_LIMIT + 10_000, chunked)
      context = HTTP::Server::Context.new(request, HTTP::Server::Response.new(IO::Memory.new))
      HTTP::Server.build_middleware([Runcobo::RequestTracker.new, LifecycleEarlyRejectHandler.new] of HTTP::Handler).call(context)
      context.response.headers["Connection"].should eq("close")
    end
  end

  it "let a client that sends the whole body first read the early response" do
    server = Runcobo::Server.new([LifecycleEarlyRejectHandler.new] of HTTP::Handler)
    server.host = "127.0.0.1"
    server.port = 0
    done = Channel(Nil).new(1)
    spawn do
      server.listen
      done.send(nil)
    end
    until server.instance.listening?
      Fiber.yield
    end
    address = server.instance.addresses.first.as(Socket::IPAddress)
    client = HTTP::Client.new(address.address, address.port)
    3.times do
      response = client.post("/files", body: IO::Memory.new("x" * 200_000))
      response.status_code.should eq(401)
      response.body.should eq("denied")
    end
    client.close
    server.close
    done.receive
  end
end
