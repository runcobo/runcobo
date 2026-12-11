require "./spec_helper"

class OpenAPISpecContract < RequestValidation::Contract
  schema do
    required :title, String
    optional :dry_run, Bool
  end

  openapi do
    field :title, desc: "Title", eg: "Hello", enum: {hello: "Greeting"}, ext: {"x-mock" => "@title"}
    field :dry_run, in: :query
  end
end

class OpenAPISpecUndocumentedContract < RequestValidation::Contract
  schema do
    required :name, String
  end
end

class OpenAPISpec < BaseAction
  post "/openapi_spec"

  call do
    render_plain "ok"
  end

  def openapi
    "an instance method named openapi still works"
  end

  openapi do
    summary "Create"
    desc "Long text"
    operation_id "spec.create"
    request OpenAPISpecUndocumentedContract
    security :bearer, :api_key
    consumes "application/json", "application/x-www-form-urlencoded"
    header "X-Device-Id", required: true, desc: "Device", eg: "ios-1"
    file :cover, optional: true, desc: "Cover", content_types: ["image/png"]
    file :photos, Array
    response 201, :item, desc: "Created"
    response 200, [:card, "common/list"]
    response 302, redirect: true
    response 409, desc: "Duplicate"
    ext({"x-status" => "beta", "x-order" => [1, 2]})
    deprecated
    hidden
  end
end

class OpenAPISpecPublic < BaseAction
  get "/openapi_spec/:id"

  call do
    render_plain "ok"
  end

  openapi do
    security nil
    request nil
  end
end

class OpenAPISpecUndocumented < BaseAction
  get "/openapi_spec_undocumented"

  call do
    render_plain "ok"
  end
end

describe "openapi declarations" do
  it "records action declarations without running them" do
    declaration = OpenAPISpec.openapi_declaration
    declaration.summary.should eq("Create")
    declaration.desc.should eq("Long text")
    declaration.operation_id.should eq("spec.create")
    declaration.request_declared?.should be_true
    declaration.request_contract.should eq(OpenAPISpecUndocumentedContract)
    declaration.security.should eq(["bearer", "api_key"])
    declaration.consumes.should eq(["application/json", "application/x-www-form-urlencoded"])
    declaration.headers.map { |header| {header.name, header.options["required"].as_bool} }.should eq([{"X-Device-Id", true}])
    declaration.files.map { |file| {file.name, file.array?} }.should eq([{"cover", false}, {"photos", true}])
    declaration.files.first.options["content_types"].as_a.map(&.as_s).should eq(["image/png"])
    declaration.responses.map { |response| {response.status, response.templates} }.should eq([
      {201, ["item"]}, {200, ["card", "common/list"]}, {302, [] of String}, {409, [] of String},
    ])
    declaration.responses[2].options["redirect"].as_bool.should be_true
    declaration.ext["x-order"].as_a.map(&.as_i).should eq([1, 2])
    declaration.deprecated?.should be_true
    declaration.hidden?.should be_true
    OpenAPISpec.new(HTTP::Server::Context.new(HTTP::Request.new("GET", "/"), HTTP::Server::Response.new(IO::Memory.new))).openapi.should eq("an instance method named openapi still works")
  end

  it "distinguishes request nil, public security and undeclared actions" do
    OpenAPISpecPublic.openapi_declaration.request_declared?.should be_true
    OpenAPISpecPublic.openapi_declaration.request_contract.should be_nil
    OpenAPISpecPublic.openapi_declaration.security.should eq([] of String)
    undocumented = OpenAPISpecUndocumented.openapi_declaration
    undocumented.request_declared?.should be_false
    undocumented.security.should be_nil
    undocumented.responses.should be_empty
  end

  it "finds the conventional contract by class name" do
    OpenAPISpec.openapi_convention_contract.should eq(OpenAPISpecContract)
    OpenAPISpecPublic.openapi_convention_contract.should be_nil
  end

  it "records contract field documentation and leaves undocumented contracts empty" do
    fields = OpenAPISpecContract.openapi_fields
    fields.map(&.name).should eq(["title", "dry_run"])
    fields.first.options["enum"].as_h["hello"].as_s.should eq("Greeting")
    fields.first.options["ext"]["x-mock"].as_s.should eq("@title")
    fields.last.options["in"].as_s.should eq("query")
    OpenAPISpecUndocumentedContract.openapi_fields.should be_empty
  end

  it "keeps validation unchanged for documented contracts" do
    OpenAPISpecContract.new.from_json(%({"title":"x","dry_run":true})).value!.title.should eq("x")
  end

  it "renders templates without their openapi block" do
    Runcobo.render_to_string("documented/item", dir: "spec/fixtures/views").should eq(%({"id":7,"secret":"hidden"}))
  end
end

private def compile_openapi_fixture(name : String) : String
  output = IO::Memory.new
  result = Process.run("crystal", ["build", "--no-codegen", "--no-color", "spec/fixtures/openapi/#{name}.cr"], output: output, error: output)
  result.success?.should be_false
  output.to_s
end

describe "openapi declaration diagnostics" do
  {
    "unknown_declaration" => "Unknown openapi declaration description",
    "extension_key"       => "Extension keys must start with x-",
    "response_type"       => "Responses name jbuilder templates",
    "contract_type"       => "Types are defined in schema",
    "contract_option"     => "Unknown field option description; write desc: instead",
    "contract_file"       => "file belongs in the action's openapi block",
    "contract_required"   => "Contract openapi blocks use field",
    "contract_enum"       => "enum: takes a literal hash of values and their meanings",
    "file_option"         => "Unknown file option example; write eg: instead",
    "action_field"        => "field belongs in the contract's openapi block",
    "document_name"       => "document takes the name of a document in openapi.yml: document :admin",
  }.each do |fixture, message|
    it "rejects #{fixture}" do
      compile_openapi_fixture(fixture).should contain(message)
    end
  end
end

require "../src/openapi/generator"

private def generator(yaml : String, actions : Hash(String, Runcobo::OpenAPI::ActionSource), routes : Array(Runcobo::Route)) : Runcobo::OpenAPI::Generator
  config = Runcobo::OpenAPI::Config.new(JSON.parse(YAML.parse("info: {title: T, version: '1'}\n" + yaml).to_json))
  templates = Jbuilder.openapi_templates("spec/fixtures/views")
  Runcobo::OpenAPI::Generator.new(Path[Dir.current], config, actions, templates, routes, "spec/fixtures/views")
end

private def generate(yaml : String, actions : Hash(String, Runcobo::OpenAPI::ActionSource), routes : Array(Runcobo::Route)) : JSON::Any
  generator(yaml, actions, routes).document
end

private def declared(&) : Runcobo::OpenAPI::ActionDeclaration
  declaration = Runcobo::OpenAPI::ActionDeclaration.new
  yield declaration
  declaration
end

describe Runcobo::OpenAPI::Generator do
  it "uses the error_response template for every error status, 422 included" do
    declaration = declared do |declaration|
      declaration.responses << Runcobo::OpenAPI::Response.new(404, [] of String, Runcobo::OpenAPI::Options.new, 1)
    end
    actions = {"Documented::Item" => Runcobo::OpenAPI::ActionSource.new(declaration, OpenAPISpecContract)}
    document = generate("error_response: errors/show\nlocales: [en]\n", actions, [Runcobo::Route.new("GET", "/items/:id", "Documented::Item")])
    responses = document["paths"]["/items/{id}"]["get"]["responses"]
    responses.as_h.keys.should eq(["200", "404", "422"])
    responses["200"]["content"]["application/json"]["schema"]["$ref"].should eq("#/components/schemas/ItemResponse")
    responses["404"]["description"].should eq("Not Found")
    responses["404"]["content"]["application/json"]["schema"]["$ref"].should eq("#/components/schemas/Error")
    responses["422"]["content"]["application/json"]["schema"]["$ref"].should eq("#/components/schemas/Error")
    document["components"]["schemas"].as_h.keys.should eq(["Error", "ItemResponse"])
    document["components"]["schemas"]["Error"]["properties"]["error"]["enum"].should eq(JSON.parse(%(["not_found"])))
    parameters = document["paths"]["/items/{id}"]["get"]["parameters"].as_a
    parameters.map { |parameter| {parameter["name"].as_s, parameter["in"].as_s} }.should eq([{"title", "query"}, {"dry_run", "query"}, {"id", "path"}])
  end

  it "skips hidden actions, the healthcheck and WebSocket routes" do
    hidden = declared { |declaration| declaration.hidden = true }
    actions = {
      "Hidden"               => Runcobo::OpenAPI::ActionSource.new(hidden, nil),
      "Runcobo::Healthcheck" => Runcobo::OpenAPI::ActionSource.new(declared { }, nil),
      "Chat"                 => Runcobo::OpenAPI::ActionSource.new(declared { }, nil),
    }
    routes = [Runcobo::Route.new("GET", "/h", "Hidden"), Runcobo::Route.new("GET", "/healthcheck", "Runcobo::Healthcheck"), Runcobo::Route.new("WS", "/chat", "Chat")]
    generate("", actions, routes)["paths"].as_h.should be_empty
  end

  it "reports templates on error responses, missing templates and paths missing from the route" do
    {
      Runcobo::OpenAPI::Response.new(404, ["item"], Runcobo::OpenAPI::Options.new, 1)   => "error bodies come from error_response",
      Runcobo::OpenAPI::Response.new(200, ["absent"], Runcobo::OpenAPI::Options.new, 1) => "documented/absent.jbuilder does not exist",
    }.each do |response, message|
      declaration = declared { |declaration| declaration.responses << response }
      actions = {"Documented::Thing" => Runcobo::OpenAPI::ActionSource.new(declaration, nil)}
      checked = generator("", actions, [Runcobo::Route.new("GET", "/t", "Documented::Thing")])
      checked.document
      checked.report.failures.join("\n").should contain(message)
    end
  end

  it "numbers repeated operation ids and adds area prefixes to colliding component names" do
    actions = {
      "Documented::Item" => Runcobo::OpenAPI::ActionSource.new(declared { }, nil),
      "Documented::Show" => Runcobo::OpenAPI::ActionSource.new(declared { }, nil),
      "Errors::Show"     => Runcobo::OpenAPI::ActionSource.new(declared { }, nil),
    }
    routes = [Runcobo::Route.new("GET", "/a", "Documented::Item"), Runcobo::Route.new("GET", "/b", "Documented::Item"),
              Runcobo::Route.new("GET", "/c", "Documented::Show"), Runcobo::Route.new("GET", "/d", "Errors::Show")]
    document = generate("", actions, routes)
    document["paths"]["/a"]["get"]["operationId"].should eq("documented.item")
    document["paths"]["/b"]["get"]["operationId"].should eq("documented.item_2")
    document["components"]["schemas"].as_h.keys.should eq(["Documented.ShowResponse", "Errors.ShowResponse", "ItemResponse"])
    document["paths"]["/d"]["get"]["responses"]["200"]["content"]["application/json"]["schema"]["$ref"].should eq("#/components/schemas/Errors.ShowResponse")
  end
end

describe Runcobo::OpenAPI::Version do
  it "rewrites 3.1 schema keywords for 3.0.3" do
    document = JSON.parse(<<-JSON)
      {"openapi": "3.1.0", "components": {"schemas": {
        "A": {"type": ["string", "null"], "exclusiveMinimum": 1, "example": {"type": ["x", "null"]}},
        "B": {"oneOf": [{"$ref": "#/components/schemas/A"}, {"type": "null"}]},
        "C": {"type": "string", "contentMediaType": "image/png"},
        "D": {"$ref": "#/components/schemas/A", "description": "Ref with a description"},
        "E": {"type": ["string", "integer"]},
        "F": {"type": "object", "properties": {"type": {"type": "string"}}}
      }}}
      JSON
    schemas = Runcobo::OpenAPI::Version.downgrade(document)["components"]["schemas"]
    Runcobo::OpenAPI::Version.downgrade(document)["openapi"].should eq("3.0.3")
    schemas["A"].should eq(JSON.parse(%({"type":"string","nullable":true,"minimum":1,"exclusiveMinimum":true,"example":{"type":["x","null"]}})))
    schemas["B"].should eq(JSON.parse(%({"allOf":[{"$ref":"#/components/schemas/A"}],"nullable":true})))
    schemas["C"].should eq(JSON.parse(%({"type":"string","format":"binary"})))
    schemas["D"].should eq(JSON.parse(%({"description":"Ref with a description","allOf":[{"$ref":"#/components/schemas/A"}]})))
    schemas["E"].should eq(JSON.parse(%({"oneOf":[{"type":"string"},{"type":"integer"}]})))
    schemas["F"]["properties"]["type"].should eq(JSON.parse(%({"type":"string"})))
  end
end
