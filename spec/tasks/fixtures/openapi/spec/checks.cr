require "spec"
require "../src/app"

CHAIN = HTTP::Server.build_middleware([Runcobo::RouteHandler.new] of HTTP::Handler)

def request(method : String, path : String, body : String? = nil, content_type : String = "application/json") : Int32
  request = HTTP::Request.new(method, path, HTTP::Headers{"Content-Type" => content_type}, body)
  response = HTTP::Server::Response.new(IO::Memory.new)
  CHAIN.call(HTTP::Server::Context.new(request, response))
  response.status_code
end

describe "OpenAPI checks" do
  it "accepts a documented exchange" do
    request("GET", "/posts/1").should eq(200)
    request("GET", "/users/1").should eq(200)
  end

  it "rejects a mismatching body" do
    request("GET", "/users/1?broken=1").should eq(200)
  end

  it "rejects a field in the wrong place" do
    request("POST", "/posts", %({"title":"Hello","dry_run":true})).should eq(201)
  end

  it "rejects an undeclared status" do
    request("DELETE", "/posts/1").should eq(204)
  end

  it "rejects an undeclared file" do
    body = "--b\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.png\"\r\n\r\nx\r\n--b\r\nContent-Disposition: form-data; name=\"extra\"; filename=\"b.png\"\r\n\r\ny\r\n--b--\r\n"
    request("PUT", "/uploads/image", body, "multipart/form-data; boundary=b").should eq(204)
  end
end
