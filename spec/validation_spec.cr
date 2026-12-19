require "./spec_helper"

class IdContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end

class ContractStrictSpec < BaseAction
  get "/contracts/strict"

  call do
    input = validate(IdContract, strict: true)
    render_json({id: input.id})
  end
end

class ContractIdSpec < BaseAction
  get "/contracts/id"
  get "/contracts/id/:id"
  post "/contracts/id"
  post "/contracts/id/:id"

  call do
    input = validate(IdContract)
    render_json({id: input.id})
  end
end

class ProfileContract < RequestValidation::Contract
  schema do
    required :name, String
    required :active, Bool
    optional :age, Int32
    optional :bio, String, nullable: true
  end

  rule :name do |name, errors|
    if name.empty?
      errors.add(:name, :too_short, {"min" => 1_i64} of String => RequestValidation::ErrorParam)
    end
  end
end

class ContractJsonSpec < BaseAction
  post "/contracts/json"

  call do
    input = validate(ProfileContract)
    render_json({name: input.name, active: input.active, age: input.age,
                 bio: input.bio, bio_present: input.bio_present?})
  end
end

class ContractLimitedSpec < BaseAction
  post "/contracts/limited"

  def max_request_body_size : Int64
    8_i64
  end

  call do
    input = validate(IdContract)
    render_json({id: input.id})
  end
end

FILTER_EVENTS = [] of String

class EventContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end

  rule :id do |id, errors|
    FILTER_EVENTS << "validation"
  end
end

class FilterLifecycleSpec < BaseAction
  post "/filters/lifecycle"
  before early_check
  before record_before
  after record_after

  def early_check
    FILTER_EVENTS << "early"
    if request.headers["Deny"]?
      render_plain "denied", status_code: 401
      byebye
    end
  end

  def record_before
    FILTER_EVENTS << "before"
  end

  def record_after
    FILTER_EVENTS << "after"
  end

  call do
    input = validate(EventContract)
    FILTER_EVENTS << "body"
    render_json({id: input.id})
  end
end

class FilterSkipSpec < FilterLifecycleSpec
  post "/filters/skip"
  skip early_check
  skip record_after
end

class FilterInheritedCallSpec < FilterLifecycleSpec
  post "/filters/inherited-call"
  after record_subclass_after

  def record_subclass_after
    FILTER_EVENTS << "subclass after"
  end
end

class UnreadableContractBody < IO
  def read(slice : Bytes) : Int32
    raise "Request body must not be read"
  end

  def write(slice : Bytes) : Nil
    raise "Not writable"
  end
end

class ExplodingContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end

  rule :id do |id, errors|
    raise "contract programming error"
  end
end

class ContractExceptionSpec < BaseAction
  get "/contracts/exception"

  call do
    validate(ExplodingContract)
    render_plain "unreachable"
  end
end

class ContractCustomErrorsSpec < BaseAction
  get "/contracts/custom-errors"

  protected def render_validation_errors(issues : Array(Runcobo::Validation::Issue), *, status_code : Int32) : HTTP::Server::Context
    render_json({codes: issues.map(&.code)}, status_code: status_code)
  end

  call do
    validate(IdContract)
    render_plain "valid"
  end
end

class MinimumIdContract < RequestValidation::Contract
  def initialize(@minimum : Int64, unknown_keys : RequestValidation::UnknownKeys = :reject)
    super(unknown_keys: unknown_keys)
  end

  schema do
    required :id, Int64
  end

  rule :id do |id, errors|
    errors.add(:id, :too_small) if id < @minimum
  end
end

class ContractFactorySpec < BaseAction
  get "/contracts/factory"

  call do
    input = validate(MinimumIdContract.new(10_i64))
    render_json({id: input.id})
  end
end

class ConfirmationContract < RequestValidation::Contract
  schema do
    required :password, String
    required :confirmation, String
  end

  rule :password, :confirmation do |password, confirmation, errors|
    errors.add(:confirmation, :does_not_match) unless password == confirmation
  end
end

class ContractConfirmationSpec < BaseAction
  post "/contracts/confirmation"

  call do
    validate(ConfirmationContract)
    render_plain "confirmed"
  end
end

class BooleanQueryContract < RequestValidation::Contract
  schema do
    required :active, Bool
    optional :amount, Float64
  end
end

class ContractBooleanSpec < BaseAction
  get "/contracts/boolean"

  call do
    input = validate(BooleanQueryContract)
    render_json({active: input.active, amount: input.amount})
  end
end

# Gathers its own input and reorders errors, as an application keeping an older API might.
class ContractHooksSpec < BaseAction
  post "/contracts/hooks"

  call do
    input = validate(ProfileContract)
    render_json({name: input.name, active: input.active})
  end

  protected def contract_input : RequestValidation::SourcedInput | HTTP::Params | RequestValidation::Input
    params = {"active" => JSON::Any.new(true)} of String => JSON::Any
    request.query_params.each { |key, value| params[key] = JSON::Any.new(value) }
    params
  end

  protected def validation_issues(contract : RequestValidation::Contract, errors : Array(RequestValidation::Error)) : Array(Runcobo::Validation::Issue)
    super.reverse
  end
end

private def validation_request(method : String, path : String, body : String | IO | Nil = nil,
                               headers = HTTP::Headers.new)
  request = HTTP::Request.new(method, path, headers, body)
  output = IO::Memory.new
  response = HTTP::Server::Response.new(output)
  context = HTTP::Server::Context.new(request, response)
  Runcobo::RouteHandler.new.call(context)
  response.close
  output.rewind
  HTTP::Client::Response.from_io(output)
end

private def json_headers
  HTTP::Headers{"Content-Type" => "application/json"}
end

private def form_headers
  HTTP::Headers{"Content-Type" => "application/x-www-form-urlencoded"}
end

describe "request contracts" do
  it "validates the input an action gathers itself and lets it reorder the issues" do
    response = validation_request("POST", "/contracts/hooks?name=Ada")
    response.status_code.should eq(200)
    JSON.parse(response.body).should eq(JSON.parse(%({"name":"Ada","active":true})))

    response = validation_request("POST", "/contracts/hooks?name=&age=1")
    response.status_code.should eq(422)
    codes = JSON.parse(response.body)["errors"].as_a.map { |error| error["code"].as_s }
    codes.should eq(["too_short", "invalid_type"])
  end

  it "converts query input to a concrete output" do
    response = validation_request("GET", "/contracts/id?id=42")
    response.status_code.should eq(200)
    JSON.parse(response.body)["id"].as_i64.should eq(42_i64)
  end

  it "returns structured validation errors without echoing the input" do
    response = validation_request("GET", "/contracts/id?id=bad")
    response.status_code.should eq(422)
    error = JSON.parse(response.body)["errors"][0]
    error["source"].as_s.should eq("request")
    error["path"].as_a.map(&.as_s).should eq(["id"])
    error["code"].as_s.should eq("invalid_type")
    error["params"]["expected"].as_s.should eq("Int64")
    response.body.should_not contain("bad")
  end

  it "strips unknown fields by default and rejects them in strict mode" do
    response = validation_request("GET", "/contracts/id?id=42&extra=value")
    response.status_code.should eq(200)
    JSON.parse(response.body).as_h.keys.should eq(["id"])

    response = validation_request("GET", "/contracts/strict?extra=secret")
    response.status_code.should eq(422)
    codes = JSON.parse(response.body)["errors"].as_a.map { |error| error["code"].as_s }
    codes.should contain("missing")
    codes.should contain("unexpected_key")
    response.body.should_not contain("secret")
  end

  it "rejects repeated scalar parameters rather than silently choosing one" do
    response = validation_request("GET", "/contracts/id?id=1&id=2")
    response.status_code.should eq(422)
    JSON.parse(response.body)["errors"][0]["code"].as_s.should eq("multiple_values")
  end

  it "rejects integer overflow" do
    validation_request("GET", "/contracts/id?id=9223372036854775808").status_code.should eq(422)
  end

  it "converts path parameters and reports invalid ones" do
    response = validation_request("GET", "/contracts/id/42")
    response.status_code.should eq(200)
    JSON.parse(response.body)["id"].as_i.should eq(42)

    response = validation_request("GET", "/contracts/id/nope")
    response.status_code.should eq(422)
    JSON.parse(response.body)["errors"][0]["path"].as_a.map(&.as_s).should eq(["id"])
  end

  it "reads a JSON body on GET like on any other method" do
    response = validation_request("GET", "/contracts/id", %({"id":3}), json_headers)
    response.status_code.should eq(200)
    JSON.parse(response.body)["id"].as_i.should eq(3)

    response = validation_request("GET", "/contracts/id/1?id=2", %({"id":3}), json_headers)
    JSON.parse(response.body)["id"].as_i.should eq(1)

    response = validation_request("GET", "/contracts/id", "id=4", form_headers)
    JSON.parse(response.body)["id"].as_i.should eq(4)
  end

  it "lets path parameters win, a JSON body replace the query, and a form body add to it" do
    response = validation_request("POST", "/contracts/id/1?id=2", %({"id":3}), json_headers)
    JSON.parse(response.body)["id"].as_i.should eq(1)

    response = validation_request("POST", "/contracts/id?id=2", %({"id":3}), json_headers)
    JSON.parse(response.body)["id"].as_i.should eq(3)

    response = validation_request("POST", "/contracts/id?id=2", "id=3", form_headers)
    response.status_code.should eq(422)
    JSON.parse(response.body)["errors"][0]["code"].as_s.should eq("multiple_values")
  end

  it "converts form values and accepts media type parameters" do
    response = validation_request("POST", "/contracts/id", "id=42",
      HTTP::Headers{"Content-Type" => "application/x-www-form-urlencoded; charset=utf-8"})
    response.status_code.should eq(200)
    JSON.parse(response.body)["id"].as_i.should eq(42)
  end

  it "keeps native body types and distinguishes missing from null" do
    response = validation_request("POST", "/contracts/json", %({"name":"Ada","active":false}), json_headers)
    response.status_code.should eq(200)
    value = JSON.parse(response.body)
    value["active"].as_bool.should be_false
    value["age"].raw.should be_nil
    value["bio_present"].as_bool.should be_false

    response = validation_request("POST", "/contracts/json", %({"name":"Ada","active":false,"bio":null}), json_headers)
    response.status_code.should eq(200)
    JSON.parse(response.body)["bio_present"].as_bool.should be_true
  end

  it "does not coerce body strings into integers or booleans" do
    response = validation_request("POST", "/contracts/json", %({"name":"Ada","active":"false","age":"20"}), json_headers)
    response.status_code.should eq(422)
    JSON.parse(response.body)["errors"].as_a.size.should eq(2)
  end

  it "rejects null for optional non-nullable fields" do
    response = validation_request("POST", "/contracts/json", %({"name":"Ada","active":true,"age":null}), json_headers)
    response.status_code.should eq(422)
    JSON.parse(response.body)["errors"][0]["code"].as_s.should eq("null_not_allowed")
  end

  it "preserves custom rule codes and parameters" do
    response = validation_request("POST", "/contracts/json", %({"name":"","active":true}), json_headers)
    response.status_code.should eq(422)
    error = JSON.parse(response.body)["errors"][0]
    error["code"].as_s.should eq("too_short")
    error["params"]["min"].as_i.should eq(1)
  end

  it "returns 400 for malformed bodies and 422 for non-object bodies" do
    response = validation_request("POST", "/contracts/json", "{", json_headers)
    response.status_code.should eq(400)
    error = JSON.parse(response.body)["errors"][0]
    error["path"].as_a.should be_empty
    error["code"].as_s.should eq("invalid_json")

    response = validation_request("POST", "/contracts/json", "[]", json_headers)
    response.status_code.should eq(422)
    JSON.parse(response.body)["errors"][0]["code"].as_s.should eq("expected_object")
  end

  it "accepts vendor media types and case-insensitive media types" do
    response = validation_request("POST", "/contracts/json", %({"name":"Ada","active":true}),
      HTTP::Headers{"Content-Type" => "Application/vnd.example+json; charset=utf-8"})
    response.status_code.should eq(200)
  end

  it "rejects bodies with unsupported or missing media types" do
    [HTTP::Headers.new, HTTP::Headers{"Content-Type" => "text/plain"}].each do |headers|
      response = validation_request("POST", "/contracts/json", "name=Ada", headers)
      response.status_code.should eq(415)
      JSON.parse(response.body)["errors"][0]["code"].as_s.should eq("unsupported_media_type")
    end
  end

  it "limits bytes read even without a content length" do
    body = IO::Memory.new(%({"id":123456789}))
    response = validation_request("POST", "/contracts/limited", body, json_headers)
    response.status_code.should eq(413)
    JSON.parse(response.body)["errors"][0]["code"].as_s.should eq("body_too_large")
    body.pos.should eq(9)
  end

  it "accepts a body exactly at the configured byte limit" do
    validation_request("POST", "/contracts/limited", %({"id":1}), json_headers).status_code.should eq(200)
  end

  it "does not turn programming errors into validation responses" do
    expect_raises(Exception, "contract programming error") do
      validation_request("GET", "/contracts/exception?id=1")
    end
  end

  it "allows applications to customize validation responses" do
    response = validation_request("GET", "/contracts/custom-errors")
    response.status_code.should eq(422)
    JSON.parse(response.body)["codes"][0].as_s.should eq("missing")
  end

  it "validates with a contract instance built with dependencies" do
    validation_request("GET", "/contracts/factory?id=10").status_code.should eq(200)
    response = validation_request("GET", "/contracts/factory?id=9")
    response.status_code.should eq(422)
    JSON.parse(response.body)["errors"][0]["code"].as_s.should eq("too_small")
  end

  it "runs cross-field rules without echoing sensitive values" do
    response = validation_request("POST", "/contracts/confirmation", "password=secret&confirmation=other", form_headers)
    response.status_code.should eq(422)
    JSON.parse(response.body)["errors"][0]["code"].as_s.should eq("does_not_match")
    response.body.should_not contain("secret")
    response.body.should_not contain("other")
    validation_request("POST", "/contracts/confirmation", "password=secret&confirmation=secret", form_headers).status_code.should eq(200)
  end

  it "uses strict boolean conversion while preserving false and decimal values" do
    response = validation_request("GET", "/contracts/boolean?active=false&amount=1.5")
    response.status_code.should eq(200)
    value = JSON.parse(response.body)
    value["active"].as_bool.should be_false
    value["amount"].as_f.should eq(1.5)
    validation_request("GET", "/contracts/boolean?active=1").status_code.should eq(422)
  end
end

describe "action filters" do
  before_each { FILTER_EVENTS.clear }

  it "runs before filters, the call block and after filters in order" do
    response = validation_request("POST", "/filters/lifecycle", %({"id":1}), json_headers)
    response.status_code.should eq(200)
    FILTER_EVENTS.should eq(["early", "before", "validation", "body", "after"])
  end

  it "skips the rest of call and the after filters when validation fails" do
    response = validation_request("POST", "/filters/lifecycle", "{}", json_headers)
    response.status_code.should eq(422)
    FILTER_EVENTS.should eq(["early", "before"])
  end

  it "can halt before the request body is read" do
    response = validation_request("POST", "/filters/lifecycle", UnreadableContractBody.new,
      HTTP::Headers{"Deny" => "yes", "Content-Type" => "application/json"})
    response.status_code.should eq(401)
    response.body.should eq("denied")
    FILTER_EVENTS.should eq(["early"])
  end

  it "skips inherited before and after filters" do
    response = validation_request("POST", "/filters/skip", %({"id":1}),
      HTTP::Headers{"Deny" => "yes", "Content-Type" => "application/json"})
    response.status_code.should eq(200)
    FILTER_EVENTS.should eq(["before", "validation", "body"])
  end

  it "runs a subclass's own filters around an inherited call block" do
    response = validation_request("POST", "/filters/inherited-call", %({"id":1}), json_headers)
    response.status_code.should eq(200)
    FILTER_EVENTS.should eq(["early", "before", "validation", "body", "after", "subclass after"])
  end
end

class StructuredDetailsContract < RequestValidation::Contract
  schema do
    required :enabled, Bool
  end
end

class StructuredBodyContract < RequestValidation::Contract
  schema do
    required :tags, Array(String)
    required :details, StructuredDetailsContract
  end
end

class StructuredBodyAction < BaseAction
  post "/contracts/structured"

  call do
    input = validate(StructuredBodyContract)
    render_json({tags: input.tags, enabled: input.details.enabled})
  end
end

describe "structured request contracts" do
  it "passes typed arrays and nested objects through the request boundary" do
    response = validation_request("POST", "/contracts/structured", %({"tags":["one","two"],"details":{"enabled":false}}), json_headers)
    response.status_code.should eq(200)
    body = JSON.parse(response.body)
    body["tags"].as_a.map(&.as_s).should eq(["one", "two"])
    body["enabled"].as_bool.should be_false
  end

  it "preserves nested error paths and array indexes" do
    response = validation_request("POST", "/contracts/structured", %({"tags":[7],"details":{"enabled":"false"}}), json_headers)
    response.status_code.should eq(422)
    errors = JSON.parse(response.body)["errors"].as_a
    errors.map(&.["path"].to_json).should eq([%(["tags",0]), %(["details","enabled"])])
  end
end

class BoundedContract < RequestValidation::Contract
  schema do
    required :name, String, filled: true, min_size: 2
    required :count, Int64, gteq: 2, lteq: 100
  end
end

class BoundedContractAction < BaseAction
  post "/contracts/bounded"

  call do
    input = validate(BoundedContract)
    render_json({name: input.name, count: input.count})
  end
end

describe "declarative field constraints" do
  it "forwards constraint paths, codes and parameters" do
    response = validation_request("POST", "/contracts/bounded", %({"name":"x","count":1}), json_headers)
    response.status_code.should eq(422)
    errors = JSON.parse(response.body)["errors"].as_a
    errors.map(&.["path"].to_json).should eq([%(["name"]), %(["count"])])
    errors.map(&.["code"].as_s).should eq(["min_size", "gteq"])
    errors.map(&.["params"]["num"].as_i).should eq([2, 2])
  end

  it "passes typed output to the action when constraints succeed" do
    response = validation_request("POST", "/contracts/bounded", %({"name":"ok","count":100}), json_headers)
    response.status_code.should eq(200)
    JSON.parse(response.body)["count"].as_i.should eq(100)
  end
end
