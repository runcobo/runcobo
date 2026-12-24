require "./spec_helper"

class ActionGroupSpec < BaseAction
  before record_shared

  get "/action_group", :list_items do
    render_plain trail
  end

  post "/action_group", :create_item, before: deny do
    render_plain "never reached"
  end

  put "/action_group/:id", :update_item, before: [record_first, record_second], after: mark_done do
    input = validate(UpdateItemContract)
    render_plain "#{input.id} #{trail}"
  end

  delete "/action_group/:id", :delete_item, skip: record_shared do
    render_plain "[#{trail}]"
  end

  # An action written as a class can share the group.
  class ShowItem < ActionGroupSpec
    get "/action_group/:id"
    before record_first

    call do
      render_plain trail
    end
  end

  @trail = [] of String

  private def trail : String
    @trail.join(" ")
  end

  private def record_shared
    @trail << "shared"
  end

  private def record_first
    @trail << "first"
  end

  private def record_second
    @trail << "second"
  end

  private def deny
    render_plain "denied after #{trail}", status_code: 403
    byebye
  end

  private def mark_done
    response.headers["X-Done"] = "yes"
  end
end

class ActionGroupSpec::UpdateItemContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end

class ActionGroupLimitSpec < BaseAction
  rate_limit to: 2, within: 1.minute

  get "/action_group_limit/first", :first do
    render_plain "first"
  end

  get "/action_group_limit/second", :second do
    render_plain "second"
  end

  get "/action_group_limit/export", :export, rate_limit: {to: 1, within: 1.minute, name: "export"} do
    render_plain "export"
  end
end

class ActionGroupGuardedSpec < BaseAction
  before deny

  post "/action_group_guarded", :change_item, rate_limit: {to: 1, within: 1.minute} do
    render_plain "never reached"
  end

  private def deny
    render_plain "denied", status_code: 401
    byebye
  end
end

class ActionGroupRescueSpec < BaseAction
  record Item, id : Int32
  ITEMS = [Item.new(1)]

  get "/action_group_rescue", :show_item do
    render_plain ITEMS[request.query_params["index"].to_i].id.to_s
  rescue error : IndexError
    render_plain "no such item", status_code: 404
  end
end

class ActionGroupHelperSpec < BaseAction
  get "/action_group_helper", :remove_item do
    render_plain delete("7")
  end

  private def delete(id : String) : String
    "deleted #{id}"
  end
end

class ActionGroupLoginSpec < BaseAction
  post "/action_group_login", :login, before: deny, rate_limit: {to: 1, within: 1.minute} do
    render_plain "never reached"
  end

  private def deny
    render_plain "denied", status_code: 401
    byebye
  end
end

# A class can hold only actions that are written as classes.
class ActionGroupClassesSpec < BaseAction
  before record

  @trail = [] of String

  private def record
    @trail << "shared"
  end
end

class ActionGroupClassesSpec::ShowItem < ActionGroupClassesSpec
  get "/action_group_classes"

  call do
    render_plain @trail.join
  end
end

# Its `call` is the one it inherits.
class ActionGroupClassesSpec::ShowOldItem < ActionGroupClassesSpec::ShowItem
  get "/action_group_classes/old"
end

ACTION_GROUP_SPEC_LINE = __LINE__

class ActionGroupOpenAPISpec < BaseAction
  post "/action_group_openapi", :create_item do
    render_plain "ok"
  end

  openapi :create_item do
    summary "Create an item"
    response 201, desc: "Created"
  end

  get "/action_group_openapi", :list_items do
    render_plain "ok"
  end
end

private def group_request(method : String, path : String) : HTTP::Client::Response
  output = IO::Memory.new
  request = HTTP::Request.new(method, path)
  request.runcobo_request_info = Runcobo::RequestInfo.new(request, peer: Socket::IPAddress.new("127.0.0.1", 1234))
  context = HTTP::Server::Context.new(request, HTTP::Server::Response.new(output))
  Runcobo::RouteHandler.new.call(context)
  context.response.close
  HTTP::Client::Response.from_io(IO::Memory.new(output.to_s))
end

describe "actions in one class" do
  it "defines an action class for each and routes to it" do
    routes = Runcobo::Action::ROUTES.select(&.action.starts_with?("ActionGroupSpec::"))
    routes.map { |route| "#{route.method} #{route.url} #{route.action}" }.should eq([
      "GET /action_group ActionGroupSpec::ListItems",
      "POST /action_group ActionGroupSpec::CreateItem",
      "PUT /action_group/:id ActionGroupSpec::UpdateItem",
      "DELETE /action_group/:id ActionGroupSpec::DeleteItem",
      "GET /action_group/:id ActionGroupSpec::ShowItem",
    ])
    ActionGroupSpec::UpdateItem.openapi_convention_contract.should eq(ActionGroupSpec::UpdateItemContract)
  end

  it "runs the shared filters, then the action's own" do
    group_request("GET", "/action_group").body.should eq("shared")
    response = group_request("PUT", "/action_group/7")
    response.body.should eq("7 shared first second")
    response.headers["X-Done"].should eq("yes")
    group_request("GET", "/action_group").headers.has_key?("X-Done").should be_false
  end

  it "lets a filter halt only its own action" do
    response = group_request("POST", "/action_group")
    response.status_code.should eq(403)
    response.body.should eq("denied after shared")
  end

  it "skips a shared filter for one action" do
    group_request("DELETE", "/action_group/7").body.should eq("[]")
  end

  it "takes actions written as classes too" do
    group_request("GET", "/action_group/7").body.should eq("shared first")
  end

  it "takes a class that holds only actions written as classes, and an inherited call" do
    group_request("GET", "/action_group_classes").body.should eq("shared")
    group_request("GET", "/action_group_classes/old").body.should eq("shared")
  end

  it "counts the shared limit for each action, and an action's own limit besides" do
    2.times { group_request("GET", "/action_group_limit/first").body.should eq("first") }
    group_request("GET", "/action_group_limit/first").status_code.should eq(429)
    group_request("GET", "/action_group_limit/second").body.should eq("second")
    group_request("GET", "/action_group_limit/export").body.should eq("export")
    group_request("GET", "/action_group_limit/export").status_code.should eq(429)
  end

  it "counts requests that the action's own filters refuse" do
    group_request("POST", "/action_group_login").status_code.should eq(401)
    group_request("POST", "/action_group_login").status_code.should eq(429)
  end

  it "doesn't count requests that the shared filters refuse" do
    2.times { group_request("POST", "/action_group_guarded").status_code.should eq(401) }
  end

  it "takes a rescue in the block, and types and constants in the class" do
    group_request("GET", "/action_group_rescue?index=0").body.should eq("1")
    group_request("GET", "/action_group_rescue?index=5").status_code.should eq(404)
  end

  it "calls a helper named like a route macro" do
    group_request("GET", "/action_group_helper").body.should eq("deleted 7")
  end

  it "keeps the file and lines of an action and its openapi block" do
    action = ActionGroupOpenAPISpec::CreateItem
    action.openapi_source_file.should eq(__FILE__)
    action.openapi_source_lines.should eq((ACTION_GROUP_SPEC_LINE + 3)..(ACTION_GROUP_SPEC_LINE + 5))
    declaration = action.openapi_declaration
    declaration.summary.should eq("Create an item")
    declaration.file.should eq(__FILE__)
    declaration.line.should eq(ACTION_GROUP_SPEC_LINE + 7)
    declaration.responses.first.line.should eq(ACTION_GROUP_SPEC_LINE + 9)
    ActionGroupOpenAPISpec::ListItems.openapi_declaration.summary.should be_nil
  end
end

private def compile_fixture(name : String) : String
  output = IO::Memory.new
  result = Process.run("crystal", ["build", "--no-codegen", "--no-color", "spec/fixtures/action_group/#{name}.cr"], output: output, error: output)
  result.success?.should be_false
  output.to_s
end

describe "actions in one class, compile-time checks" do
  {
    "undefined_method"           => "In spec/fixtures/action_group/undefined_method.cr:6:18",
    "route_only"                 => "get \"/items\" in FixtureGroup needs a name for its action",
    "missing_name"               => "get \"/items/:id\" in FixtureGroup needs a name for its action",
    "missing_call"               => "get \"/items/:id\" in FixtureGroup::ShowItem needs a name for its action: get \"/items/:id\", :show_item do. An action written as a class needs call do instead",
    "missing_call_custom_method" => "route \"LINK\", \"/items\" in FixtureGroup needs call do",
    "filter_below"               => "before authenticate must be written above the actions of FixtureGroup; FixtureGroup::ShowItem would not get it",
    "rate_limit_below"           => "rate_limit must be written above the actions of FixtureGroup",
    "same_limit_name"            => "rate_limit: FixtureGroup::ShowItem already has a limit named default",
    "same_name"                  => "FixtureGroup already has ShowItem; give each action a different name",
    "unknown_openapi"            => "openapi :shwo_item: FixtureGroup has no action named shwo_item above this line",
    "unknown_skip"               => "skip authenticate: no such filter is declared on FixtureGroup::ShowItem",
  }.each do |fixture, message|
    it "rejects #{fixture}" do
      compile_fixture(fixture).should contain(message)
    end
  end

  it "points at the route that has no action" do
    compile_fixture("route_only").should contain("In spec/fixtures/action_group/route_only.cr:4:7")
    compile_fixture("missing_call").should contain("In spec/fixtures/action_group/missing_call.cr:10:7")
  end
end
