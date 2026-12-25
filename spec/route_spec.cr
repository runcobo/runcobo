require "./spec_helper"

class EightKindsRouterSpec < BaseAction
  get "/get/example"
  post "/post/example"
  put "/put/example"
  delete "/delete/example"
  options "/options/example"
  patch "/patch/example"
  route "LINK", "/link/example"
  head "/head/example"

  call do
    render_plain request.path
  end
end

class ComputedRoutesSpec < BaseAction
  get "/computed/never" if ENV["RUNCOBO_NEVER_SET"]?
  get "/computed/always" unless ENV["RUNCOBO_NEVER_SET"]?
  %w(one two).each { |name| get "/computed/#{name}" }
  %w(LINK UNLINK).each { |method| route method, "/computed" }

  call do
    render_plain "#{request.method} #{request.path}"
  end
end

class DecodedNameRouteContract < RequestValidation::Contract
  schema do
    required :name, String
  end
end

class DecodedRouteSpec < BaseAction
  get "/decoded/:name/suffix"

  call do
    input = validate(DecodedNameRouteContract)
    render_plain "#{input.name}|#{request.route_params["name"]}"
  end
end

describe "Route" do
  client = run_server

  it "eight_kinds_route" do
    client.get("/get/example").body.should eq "/get/example"
    client.post("/post/example").body.should eq "/post/example"
    client.put("/put/example").body.should eq "/put/example"
    client.delete("/delete/example").body.should eq "/delete/example"
    client.patch("/patch/example").body.should eq "/patch/example"
    client.options("/options/example").body.should eq "/options/example"
    client.patch("/patch/example").body.should eq "/patch/example"
    client.exec("LINK", "/link/example").body.should eq "/link/example"
    client.head("/head/example").body.should eq "" # HEAD request always returns blank response
  end

  it "adds routes in a condition or a loop" do
    client.get("/computed/never").status_code.should eq(404)
    %w(always one two).each { |name| client.get("/computed/#{name}").body.should eq("GET /computed/#{name}") }
    %w(LINK UNLINK).each { |method| client.exec(method, "/computed").body.should eq("#{method} /computed") }
  end

  it "decodes each route parameter after matching the raw path" do
    {
      "%E5%BC%A0%E4%B8%89" => "张三",
      "%30%34%32"          => "042",
      "a%2Fb"              => "a/b",
      "a+b"                => "a+b",
      "100%25"             => "100%",
      "plain"              => "plain",
    }.each do |raw, decoded|
      response = client.get("/decoded/#{raw}/suffix")
      response.status_code.should eq(200)
      response.body.should eq("#{decoded}|#{decoded}")
    end
  end
end
