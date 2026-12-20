require "./spec_helper"

class ActionResponseSpecAction < BaseAction
  call do
    response.headers["ETag"] = %("v1")
    response.content_type = "text/csv"
    render_body "id\n1\n", content_type: "text/csv"
  end
end

describe "Runcobo::Action#response" do
  it "is the context's response" do
    output = IO::Memory.new
    context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/"), HTTP::Server::Response.new(output))
    action = ActionResponseSpecAction.new(context)
    action.response.should be(context.response)
    action.call
    context.response.close
    response = HTTP::Client::Response.from_io(IO::Memory.new(output.to_s))
    response.headers["ETag"].should eq(%("v1"))
    response.content_type.should eq("text/csv")
    response.body.should eq("id\n1\n")
  end
end
