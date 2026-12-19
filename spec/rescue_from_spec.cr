require "./spec_helper"
require "log/spec"

class RescueSpecForbidden < Exception
end

class RescueSpecConflict < Exception
end

class RescueSpecSpecificConflict < RescueSpecConflict
end

class RescueSpecUnhandled < Exception
end

class RescueSpecFailingMiddleware
  include HTTP::Handler

  def call(context)
    raise RescueSpecUnhandled.new("down")
  end
end

abstract class RescueSpecBaseAction < BaseAction
  rescue_from RescueSpecForbidden, with: forbidden
  rescue_from RescueSpecConflict, with: conflict

  property failure : Exception? = nil

  private def forbidden(error : RescueSpecForbidden)
    render_json({error: "forbidden", message: error.message}, status_code: 403)
  end

  private def conflict(error : RescueSpecConflict)
    render_json({error: "conflict"}, status_code: 409)
  end
end

class RescueSpecRaising < RescueSpecBaseAction
  call do
    raise failure.not_nil!
  end
end

class RescueSpecOverriding < RescueSpecBaseAction
  rescue_from RescueSpecSpecificConflict, with: specific_conflict

  call do
    raise failure.not_nil!
  end

  private def specific_conflict(error : RescueSpecSpecificConflict)
    render_json({error: "specific_conflict"}, status_code: 409)
  end
end

class RescueSpecLaterDeclaration < BaseAction
  rescue_from RescueSpecSpecificConflict, with: specific
  rescue_from RescueSpecConflict, with: general

  call do
    raise RescueSpecSpecificConflict.new
  end

  private def specific(error)
    render_plain "specific"
  end

  private def general(error)
    render_plain "general"
  end
end

class RescueSpecFromFilter < RescueSpecBaseAction
  before deny

  call do
    render_plain "never"
  end

  private def deny
    raise RescueSpecForbidden.new("by filter")
  end
end

class RescueSpecPartialOutput < RescueSpecBaseAction
  after fail_late

  call do
    context.response.headers["Set-Cookie"] = "session=leaked"
    render_plain "partial"
  end

  private def fail_late
    raise RescueSpecConflict.new
  end
end

class RescueSpecHeadersSent < RescueSpecBaseAction
  call do
    context.response.print "started"
    context.response.flush
    raise RescueSpecForbidden.new
  end
end

class RescueSpecSilentHandler < BaseAction
  rescue_from RescueSpecForbidden, with: silent

  call do
    raise RescueSpecForbidden.new("ignored")
  end

  private def silent(error)
  end
end

class RescueSpecFailingHandler < BaseAction
  rescue_from RescueSpecForbidden, with: broken

  call do
    raise RescueSpecForbidden.new
  end

  private def broken(error)
    raise RescueSpecUnhandled.new("handler broke")
  end
end

private def rescue_context(headers = HTTP::Headers.new)
  output = IO::Memory.new
  context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/", headers), HTTP::Server::Response.new(output))
  {context, output}
end

private def rescue_response(context, output) : HTTP::Client::Response
  context.response.close
  HTTP::Client::Response.from_io(IO::Memory.new(output.to_s))
end

describe "rescue_from" do
  it "renders an inherited handler for a matching exception" do
    context, output = rescue_context
    action = RescueSpecRaising.new(context)
    action.failure = RescueSpecForbidden.new("no access")
    action.call
    response = rescue_response(context, output)
    response.status_code.should eq(403)
    JSON.parse(response.body).should eq(JSON.parse(%({"error":"forbidden","message":"no access"})))
  end

  it "matches subclasses of the declared exception" do
    context, output = rescue_context
    action = RescueSpecRaising.new(context)
    action.failure = RescueSpecSpecificConflict.new
    action.call
    rescue_response(context, output).body.should eq(%({"error":"conflict"}))
  end

  it "prefers the subclass's handlers to the parent's" do
    context, output = rescue_context
    action = RescueSpecOverriding.new(context)
    action.failure = RescueSpecSpecificConflict.new
    action.call
    rescue_response(context, output).body.should eq(%({"error":"specific_conflict"}))

    context, output = rescue_context
    action = RescueSpecOverriding.new(context)
    action.failure = RescueSpecForbidden.new
    action.call
    rescue_response(context, output).status_code.should eq(403)
  end

  it "prefers the most recently declared handler" do
    context, output = rescue_context
    RescueSpecLaterDeclaration.new(context).call
    rescue_response(context, output).body.should eq("general")
  end

  it "handles exceptions raised in filters" do
    context, output = rescue_context
    RescueSpecFromFilter.new(context).call
    response = rescue_response(context, output)
    response.status_code.should eq(403)
    response.body.should contain("by filter")
  end

  it "discards what the action wrote before the failure but keeps the request ID" do
    context, output = rescue_context(HTTP::Headers{"X-Request-Id" => "trace-rescue"})
    context.response.headers["X-Request-Id"] = "trace-rescue"
    RescueSpecPartialOutput.new(context).call
    response = rescue_response(context, output)
    response.status_code.should eq(409)
    response.body.should eq(%({"error":"conflict"}))
    response.headers["Set-Cookie"]?.should be_nil
    response.headers["X-Request-Id"].should eq("trace-rescue")
  end

  it "logs a handled exception at debug level" do
    context, _output = rescue_context
    Log.capture("runcobo", level: :debug) do |logs|
      RescueSpecFromFilter.new(context).call
      logs.next(:debug, /rescued_exception .*handler=forbidden status=403 error=RescueSpecForbidden/)
    end
  end

  it "logs an error when the handler leaves a server error" do
    context, output = rescue_context
    Log.capture("runcobo") do |logs|
      RescueSpecSilentHandler.new(context).call
      logs.next(:error, /rescued_exception .*handler=silent status=500/)
      logs.entry.exception.try(&.message).should eq("ignored")
    end
    rescue_response(context, output).status_code.should eq(500)
  end

  it "re-raises exceptions without a handler" do
    context, _output = rescue_context
    action = RescueSpecRaising.new(context)
    action.failure = RescueSpecUnhandled.new("boom")
    expect_raises(RescueSpecUnhandled, "boom") { action.call }
  end

  it "re-raises once the response headers were sent" do
    context, _output = rescue_context
    expect_raises(RescueSpecForbidden) { RescueSpecHeadersSent.new(context).call }
  end

  it "lets an exception raised by the handler reach the error handler" do
    context, _output = rescue_context
    expect_raises(RescueSpecUnhandled, "handler broke") { RescueSpecFailingHandler.new(context).call }
  end
end

describe Runcobo::ErrorHandler do
  it "logs the status its renderer chose" do
    output = IO::Memory.new
    context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/maintenance"), HTTP::Server::Response.new(output))
    errors = Runcobo::ErrorHandler.new do |ctx, _error|
      ctx.response.status_code = 503
    end
    chain = HTTP::Server.build_middleware([errors, RescueSpecFailingMiddleware.new] of HTTP::Handler)
    Log.capture("runcobo") do |logs|
      chain.call(context)
      logs.next(:error, /unhandled_exception .*path=\/maintenance status=503/)
    end
  end
end
