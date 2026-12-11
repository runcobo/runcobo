require "spec"
require "../src/app"

DOCS = HTTP::Server.build_middleware([Runcobo::RouteHandler.new, Runcobo::RouteNotFoundHandler.new] of HTTP::Handler)

def get(path : String) : HTTP::Client::Response
  io = IO::Memory.new
  response = HTTP::Server::Response.new(io)
  DOCS.call(HTTP::Server::Context.new(HTTP::Request.new("GET", path), response))
  response.close
  HTTP::Client::Response.from_io(io.rewind)
end

describe "Swagger UI" do
  it "serves the page, documents and saved assets" do
    page = get("/docs")
    page.status_code.should eq(200)
    page.body.should contain("https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.36.0/swagger-ui-bundle.js")
    page.body.should contain(%({"name":"main","url":"/docs/documents/0"}))
    get("/docs/documents/0").body.should contain(%("openapi"))
    get("/docs/documents/9").status_code.should eq(404)
    get("/docs/ui/swagger-ui.css").body.should contain("run bin/cobo openapi --vendor-ui")
    get("/docs/ui/../config/openapi/openapi.yml").status_code.should eq(404)

    Dir.mkdir_p("swagger/ui")
    File.write("swagger/ui/swagger-ui-bundle.js", "bundle")
    get("/docs").body.should contain(%(src="/docs/ui/swagger-ui-bundle.js"))
    get("/docs/ui/swagger-ui-bundle.js").body.should eq("bundle")
  end
end
