require "./spec_helper"
require "../../src/openapi/config"
require "../../src/commands/openapi"
require "http/server"

module OpenAPITaskSpec
  def self.config(yaml : String) : Runcobo::OpenAPI::Config
    Runcobo::OpenAPI::Config.new(JSON.parse(YAML.parse(yaml).to_json))
  end

  def self.project(root : Path)
    FileUtils.cp_r((TaskSpec::ROOT / "spec/tasks/fixtures/openapi").to_s + "/.", root.to_s)
    Dir.mkdir(root / "lib")
    Dir.glob((TaskSpec::ROOT / "lib/*").to_s).each do |dependency|
      File.symlink(dependency, root / "lib" / Path[dependency].basename)
    end
    File.symlink(TaskSpec::ROOT, root / "lib/runcobo")
  end

  def self.cobo(root : Path, args : Array(String))
    Runcobo::Tasks::Runner.new.run((TaskSpec::ROOT / "bin/cobo").to_s, ["--root", root.to_s] + args,
      chdir: TaskSpec::ROOT, capture: true, check: false)
  end
end

describe Runcobo::Tasks::OpenAPISetup do
  it "writes the settings and swagger directory, keeping existing files" do
    Runcobo::Tasks.temporary_directory("openapi-setup-") do |root|
      File.write(root / "shard.yml", "name: blog-app\nversion: 0.1.0\n")
      output = IO::Memory.new
      Runcobo::Tasks::OpenAPISetup.new(root, output).run
      output.to_s.should contain("  create  config/openapi/openapi.yml")
      output.to_s.should contain("  create  swagger/.gitkeep")
      config = Runcobo::OpenAPI::Config.load(root)
      config.info["title"].as_s.should eq("Blog App API")
      config.output.should eq("swagger/openapi.json")
      config.error_response.should be_nil
      Runcobo::OpenAPI::Config.enabled?(root).should be_true

      File.exists?(root / "AGENTS.md").should be_false

      File.write(root / "AGENTS.md", "# Blog\n")
      File.write(root / "config/openapi/openapi.yml", "edited")
      output = IO::Memory.new
      Runcobo::Tasks::OpenAPISetup.new(root, output).run
      output.to_s.should contain("  skip    config/openapi/openapi.yml (exists)")
      File.read(root / "config/openapi/openapi.yml").should eq("edited")
      output.to_s.should contain("  append  AGENTS.md")
      File.read(root / "AGENTS.md").should contain("## OpenAPI")
      File.read(root / "AGENTS.md").should contain("| operationId |")
      output = IO::Memory.new
      Runcobo::Tasks::OpenAPISetup.new(root, output).run
      output.to_s.should contain("  skip    AGENTS.md (has an OpenAPI section)")
    end
  end

  it "is reachable as cobo add openapi" do
    Runcobo::Tasks.temporary_directory("openapi-setup-") do |root|
      File.write(root / "shard.yml", "name: blog\nversion: 0.1.0\n")
      Runcobo::Tasks::Command.run(["add", "openapi"], root)
      File.file?(root / "config/openapi/openapi.yml").should be_true
      expect_raises(ArgumentError, "Usage: cobo add deploy") { Runcobo::Tasks::Command.run(["add", "openapi", "--x"], root) }
    end
  end
end

describe Runcobo::OpenAPI::Config do
  base = "info: {title: T, version: 1.0.0}\n"

  it "reads defaults and global settings" do
    config = OpenAPITaskSpec.config(base + <<-YAML)
      locales: [en, ja]
      security_schemes: {bearer: {type: http, scheme: bearer}}
      security: [bearer]
      default_responses: {401: {desc: Sign in, when: authenticated}, 500: {desc: Broken}}
      headers: [{name: X-App, required: true}]
      YAML
    config.version.should eq("3.1.0")
    config.locales.should eq(["en", "ja"])
    config.locale.should eq("en")
    config.default_responses.should eq([{401, "Sign in", true}, {500, "Broken", false}])
    config.headers.first["name"].as_s.should eq("X-App")
    config.info["version"].as_s.should eq("1.0.0")
  end

  {
    "unknown: 1"                                  => "unknown key unknown",
    "version: 3.0.0"                              => "version must be 3.1.0 or 3.0.3",
    "format: xml"                                 => "format must be json or yaml",
    "format: yaml\noutput: swagger/openapi.json"  => "output swagger/openapi.json must end with .yaml or .yml",
    "documents: {admin: {prefix: admin}}"         => "documents.admin.prefix must start with /",
    "documents: {admin: {path: /admin}}"          => "unknown key documents.admin.path",
    "documents: {admin: {headers: [{label: X}]}}" => "unknown documents.admin.header key label",
    "security: [bearer]"                          => "security uses bearer, which is not in security_schemes",
    "default_responses: {401: {when: always}}"    => "when: must be authenticated",
    "headers: [{name: X-App, description: Nope}]" => "unknown header key description",
  }.each do |yaml, message|
    it "rejects #{yaml}" do
      expect_raises(Runcobo::OpenAPI::Error, message) { OpenAPITaskSpec.config(base + yaml) }
    end
  end

  it "reads documents, formats and locale outputs" do
    config = OpenAPITaskSpec.config(base + <<-YAML)
      format: yaml
      servers: [{url: https://api.example.com}]
      error_response: errors/show
      default_responses: {401: {desc: Sign in}}
      headers: [{name: X-App}]
      documents:
        admin:
          prefix: /admin
          info: {title: Admin API, version: 3}
          servers: [{url: https://admin.example.com}]
          error_response: admin/errors/show
          default_responses: {}
          headers: [{name: X-Admin, required: true}]
        partner: {output: swagger/partner.yml}
      YAML
    config.output.should eq("swagger/openapi.yaml")
    config.documents.map { |document| {document.name, document.prefix, document.output, document.info["title"].as_s} }.should eq([
      {nil, nil, "swagger/openapi.yaml", "T"},
      {"admin", "/admin", "swagger/openapi.admin.yaml", "Admin API"},
      {"partner", nil, "swagger/partner.yml", "T"},
    ])
    admin, partner = config.documents[1], config.documents[2]
    admin.info["version"].should eq("3")
    admin.servers.should eq(JSON.parse(%([{"url":"https://admin.example.com"}])))
    admin.error_response.should eq("admin/errors/show")
    admin.default_responses.should be_empty
    admin.headers.map(&.["name"].as_s).should eq(["X-Admin"])
    admin.source.should eq("documents.admin in config/openapi/openapi.yml")
    partner.servers.should eq(JSON.parse(%([{"url":"https://api.example.com"}])))
    partner.error_response.should eq("errors/show")
    partner.default_responses.should eq([{401, "Sign in", false}])
    partner.headers.map(&.["name"].as_s).should eq(["X-App"])
    config.documents[1].output_for("ja", "en").should eq("swagger/openapi.admin.ja.yaml")
    config.documents[1].output_for("en", "en").should eq("swagger/openapi.admin.yaml")
  end

  it "requires info with a title and version" do
    expect_raises(Runcobo::OpenAPI::Error, "info with title and version is required") { OpenAPITaskSpec.config("version: 3.1.0") }
    expect_raises(Runcobo::OpenAPI::Error, "info needs title and version") { OpenAPITaskSpec.config("info: {title: T}") }
  end
end

describe "cobo openapi" do
  it "explains how to turn OpenAPI on when the settings are missing" do
    Runcobo::Tasks.temporary_directory("openapi-off-") do |root|
      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should_not eq(0)
      result.error.should contain("Run cobo add openapi first")
    end
  end

  it "writes the document from routes, contracts and templates without a database" do
    Runcobo::Tasks.temporary_directory("openapi-project-") do |root|
      OpenAPITaskSpec.project(root)
      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should eq(0), result.output + result.error
      result.output.should contain("Wrote swagger/openapi.json (6 operations)")
      Dir.glob((root / ".cobo-openapi-*.cr").to_s).should be_empty
      document = JSON.parse(File.read(root / "swagger/openapi.json"))
      schemas = document["components"]["schemas"]
      paths = document["paths"]

      document["openapi"].should eq("3.1.0")
      document["security"].should eq(JSON.parse(%([{"bearer":[]}])))
      paths.as_h.keys.should eq(["/feed", "/posts", "/posts/{id}", "/uploads/image", "/users/{id}"])

      create = paths["/posts"]["post"]
      create["operationId"].should eq("posts.createPost")
      create["tags"].should eq(JSON.parse(%(["Posts"])))
      create["summary"].should eq("Create a post")
      create["x-apifox-status"].should eq("integrating")
      create["x-apifox-folder"].should eq("Posts")
      create["parameters"].as_a.map { |parameter| {parameter["name"].as_s, parameter["in"].as_s} }.should eq([
        {"dry_run", "query"}, {"X-Client-Version", "header"}, {"X-Device-Id", "header"},
      ])
      multipart = create["requestBody"]["content"]["multipart/form-data"]
      multipart["schema"]["$ref"].should eq("#/components/schemas/CreatePost")
      multipart["encoding"]["cover"]["contentType"].should eq("image/png, image/jpeg")
      multipart["example"]["title"].should eq("First post")
      multipart["example"]["cover"].should eq("cover.png")
      multipart["example"]["status"].should eq("published")
      create["responses"].as_h.keys.should eq(["201", "409", "422", "401"])
      create["responses"]["201"]["content"]["application/json"]["schema"]["$ref"].should eq("#/components/schemas/CreatePostResponse")
      create["responses"]["201"]["content"]["application/json"]["example"].should eq(JSON.parse(%({"id":0,"title":"First post"})))
      create["responses"]["422"]["content"]["application/json"]["schema"]["$ref"].should eq("#/components/schemas/ValidationErrors")

      body = schemas["CreatePost"]
      body["required"].should eq(JSON.parse(%(["title"])))
      body["properties"]["title"].should eq(JSON.parse(%({"type":"string","minLength":1,"maxLength":100,"description":"Title, unique per author","example":"First post"})))
      body["properties"]["status"]["enum"].should eq(JSON.parse(%(["draft","published"])))
      body["properties"]["status"]["x-apifox-enum"].should eq(JSON.parse(%([{"value":"draft","name":"Draft","description":""},{"value":"published","name":"Published","description":""}])))
      body["x-apifox-orders"].as_a.first(2).should eq(JSON.parse(%(["title","status"])).as_a)
      body["properties"]["score"].should eq(JSON.parse(%({"type":["number","null"],"format":"double","maximum":10.0,"exclusiveMinimum":0.0})))
      body["properties"]["tags"]["items"]["$ref"].should eq("#/components/schemas/Tag")
      body["properties"]["meta"].should eq(JSON.parse(%({"x-apifox-mock":"{}"})))
      body["properties"]["cover"]["contentMediaType"].should eq("application/octet-stream")
      body["properties"].as_h.has_key?("dry_run").should be_false
      schemas["Tag"]["additionalProperties"].should eq(false)

      response = schemas["CreatePostResponse"]
      response["properties"].as_h.keys.should eq(["id", "title"])
      response["properties"]["id"]["description"].should eq("ID")

      show = paths["/posts/{id}"]["get"]
      show["deprecated"].should eq(true)
      show["security"].should eq(JSON.parse(%([{"api_key":[]},{"bearer":[]}])))
      show["parameters"][0].should eq(JSON.parse(%({"name":"id","in":"path","required":true,"description":"ID","schema":{"type":"integer","format":"int64","exclusiveMinimum":0}})))
      show["parameters"][1]["style"].should eq("form")
      show["responses"].as_h.keys.should eq(["200", "404", "422", "401"])
      shown = schemas["ShowPostResponse"]["properties"]
      shown["created_at"].should eq(JSON.parse(%({"type":"string","format":"date-time","description":"Created at"})))
      shown["cover_url"]["type"].should eq(JSON.parse(%(["string","null"])))
      schemas["ShowPostResponse"]["required"].as_a.includes?("cover_url").should be_false
      shown["author"].should eq(JSON.parse(%({"$ref":"#/components/schemas/User","description":"Author"})))
      shown["comments"]["items"]["allOf"][0]["$ref"].should eq("#/components/schemas/User")
      example = show["responses"]["200"]["content"]["application/json"]["example"]
      example["comments"].should eq(JSON.parse(%([{"name":"Tom","body":"string"}])))
      example["status"].should eq("draft")
      example["tags"].should eq(JSON.parse(%(["crystal"])))

      users = paths["/users/{id}"]["get"]
      users["security"].should eq(JSON.parse("[]"))
      users["responses"].as_h.keys.should eq(["200"])
      users["parameters"][0]["schema"].should eq(JSON.parse(%({"type":"string"})))
      schemas["ShowResponse"].should eq(JSON.parse(%({"$ref":"#/components/schemas/User"})))

      upload = paths["/uploads/image"]["put"]
      upload["requestBody"]["content"]["multipart/form-data"]["schema"]["required"].should eq(JSON.parse(%(["file"])))
      upload["responses"]["204"].should eq(JSON.parse(%({"description":"No Content"})))
      paths["/feed"]["get"]["responses"]["200"]["content"].as_h.keys.should eq(["text/event-stream"])
      paths["/feed"]["get"]["operationId"].should eq("feed")
      result.error.should contain("warning: fields without desc")

      checked = OpenAPITaskSpec.cobo(root, ["openapi", "--check"])
      checked.exit_code.should eq(0), checked.output + checked.error
      checked.output.should contain("swagger/openapi.json is up to date")
      File.write(root / "swagger/openapi.json", "{}")
      stale = OpenAPITaskSpec.cobo(root, ["openapi", "--check"])
      stale.exit_code.should_not eq(0)
      stale.error.should contain("swagger/openapi.json is out of date")

      explained = OpenAPITaskSpec.cobo(root, ["openapi", "--explain", "posts.createPost"])
      explained.exit_code.should eq(0), explained.output + explained.error
      explained.output.should contain("posts.createPost  POST /posts  Posts::CreatePost (src/actions/posts/create_post.cr)")
      explained.output.should contain("dry_run: query (in: in src/contracts/posts/create_post_contract.cr:25)")
      explained.output.should contain("title: body (convention: POST → body)")
      explained.output.should contain("response 422 (convention: the action validates a contract)")
      explained.output.should contain("response 401 (default_responses in config/openapi/openapi.yml)")
      explained.output.should contain("undeclared fields of posts/create_post.jbuilder: review_score")

      File.write(root / "config/openapi/openapi.yml", File.read(root / "config/openapi/openapi.yml") + "strict: true\n")
      strict = OpenAPITaskSpec.cobo(root, ["openapi"])
      strict.exit_code.should_not eq(0)
      strict.error.should contain("error: fields without desc")
    end
  end

  it "translates, splits documents and writes OpenAPI 3.0.3 as YAML" do
    Runcobo::Tasks.temporary_directory("openapi-documents-") do |root|
      OpenAPITaskSpec.project(root)
      config = root / "config/openapi/openapi.yml"
      File.write(config, File.read(config).sub("locales: [en]", "locales: [en, zh]") +
                         "documents:\n  uploads: {prefix: /uploads, info: {title: Upload API}}\n  streams: {}\n")
      feed = root / "src/actions/feed.cr"
      File.write(feed, File.read(feed).sub("    response 200,", "    document :streams\n    response 200,"))

      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should eq(0), result.output + result.error
      result.error.should contain("warning: translations missing in config/openapi/locales/zh.yml")
      %w(openapi.json openapi.zh.json openapi.uploads.json openapi.uploads.zh.json openapi.streams.json).each do |name|
        File.file?(root / "swagger" / name).should be_true
      end
      main = JSON.parse(File.read(root / "swagger/openapi.json"))
      main["paths"].as_h.keys.should eq(["/posts", "/posts/{id}", "/users/{id}"])
      uploads = JSON.parse(File.read(root / "swagger/openapi.uploads.json"))
      uploads["info"]["title"].should eq("Upload API")
      uploads["paths"].as_h.keys.should eq(["/uploads/image"])
      uploads["components"]["schemas"]?.try(&.as_h.has_key?("CreatePost")).should be_falsey
      JSON.parse(File.read(root / "swagger/openapi.streams.json"))["paths"].as_h.keys.should eq(["/feed"])

      Dir.mkdir_p(root / "config/openapi/locales")
      File.write(root / "config/openapi/locales/zh.yml", %("Old.id": {"source":"ID","text":"编号"}))
      extracted = OpenAPITaskSpec.cobo(root, ["openapi", "--extract", "zh"])
      extracted.exit_code.should eq(0), extracted.output + extracted.error
      extracted.output.should contain("entries to config/openapi/locales/zh.yml")
      locale = root / "config/openapi/locales/zh.yml"
      entries = YAML.parse(File.read(locale))
      entries["CreatePost.title"]["source"].should eq("Title, unique per author")
      entries["CreatePost.status"]["enum"].as_h.keys.map(&.as_s).should eq(["draft", "published"])
      entries["operations.posts.createPost"]["source"].should eq("Create a post")
      entries["operations.posts.createPost.responses.409"]["source"].should eq("The author already has a post with this title")
      entries["ShowPost.id"]["text"].should eq("编号")
      OpenAPITaskSpec.cobo(root, ["openapi", "--extract", "zh"]).output.should contain("Added 0 entries")
      File.write(locale, File.read(locale)
        .sub(%("CreatePost.title": {"source":"Title, unique per author","text":""}),
          %("CreatePost.title": {"source":"Title, unique per author","text":"标题"}))
        .sub(%("operations.posts.createPost": {"source":"Create a post","text":""}),
          %("operations.posts.createPost": {"source":"Create a post","text":"发布文章"})) +
                         %("Gone.field": {"source":"Old","text":"旧"}\n))
      OpenAPITaskSpec.cobo(root, ["openapi"]).error.should contain("translations of positions that no longer exist in config/openapi/locales/zh.yml")
      chinese = JSON.parse(File.read(root / "swagger/openapi.zh.json"))
      chinese["paths"]["/posts"]["post"]["summary"].should eq("发布文章")
      chinese["components"]["schemas"]["CreatePost"]["properties"]["title"]["description"].should eq("标题")
      chinese["components"]["schemas"]["CreatePost"]["properties"]["status"]["description"].should eq("Post status")
      main = JSON.parse(File.read(root / "swagger/openapi.json"))
      main["components"]["schemas"]["CreatePost"]["properties"]["title"]["description"].should eq("Title, unique per author")

      contract = root / "src/contracts/posts/create_post_contract.cr"
      File.write(contract, File.read(contract).sub("Title, unique per author", "Post title"))
      OpenAPITaskSpec.cobo(root, ["openapi"]).error.should contain(%(CreatePost.title: was "Title, unique per author", now "Post title"))
      JSON.parse(File.read(root / "swagger/openapi.zh.json"))["components"]["schemas"]["CreatePost"]["properties"]["title"]["description"].should eq("Post title")

      File.write(config, File.read(config).sub("version: 3.1.0", "version: 3.0.3").sub("output: swagger/openapi.json", "format: yaml"))
      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should eq(0), result.output + result.error
      result.output.should contain("Wrote swagger/openapi.yaml")
      yaml = JSON.parse(YAML.parse(File.read(root / "swagger/openapi.yaml")).to_json)
      yaml["openapi"].should eq("3.0.3")
      score = yaml["components"]["schemas"]["CreatePost"]["properties"]["score"]
      score["type"].should eq("number")
      score["nullable"].should eq(true)
      score["minimum"].should eq(0.0)
      score["exclusiveMinimum"].should eq(true)
      cover = yaml["paths"]["/posts/{id}"]["get"]["responses"]["200"]["content"]["application/json"]["schema"]
      File.read(root / "swagger/openapi.yaml").should_not contain(%("null"))
      File.read(root / "swagger/openapi.yaml").should_not contain("contentMediaType")
      cover.should_not be_nil
    end
  end

  it "gives each version document its own settings, tags and component names" do
    Runcobo::Tasks.temporary_directory("openapi-versions-") do |root|
      OpenAPITaskSpec.project(root)
      OpenAPITaskSpec.cobo(root, ["openapi"]).exit_code.should eq(0)
      %w(v1 v2).each do |version|
        Dir.mkdir_p(root / "src/actions/#{version}/posts")
        Dir.mkdir_p(root / "src/views/#{version}/posts")
        Dir.mkdir_p(root / "src/views/#{version}/errors")
        File.write(root / "src/actions/#{version}/posts/show.cr", <<-CRYSTAL)
          class #{version.upcase}::Posts::Show < BaseAction
            get "/#{version}/posts/:id"

            call do
              render
            end

            openapi do
              request nil
              response 404, desc: "Not found"
            end
          end
          CRYSTAL
        File.write(root / "src/views/#{version}/posts/show.jbuilder", <<-JBUILDER)
          json.title "Hello"
          openapi do
            field :title, String, desc: "#{version} title", eg: "Hello"
          end
          JBUILDER
        File.write(root / "src/views/#{version}/errors/show.jbuilder", <<-JBUILDER)
          json.#{version}_error "x"
          openapi do
            field :#{version}_error, String, desc: "Error", eg: "x"
          end
          JBUILDER
      end
      config = root / "config/openapi/openapi.yml"
      File.write(config, File.read(config).sub("locales: [en]", "locales: [en, zh]") + <<-YAML)
        documents:
          v1:
            prefix: /v1
            info: {version: 1.9.0}
            error_response: v1/errors/show
          v2:
            prefix: /v2
            info: {title: Blog API V2, version: 2.0.0}
            servers: [{url: https://v2.example.com}]
            error_response: v2/errors/show
            default_responses: {}
            headers: [{name: X-Signature, required: true, desc: Signature, eg: abc}]
          rest: {prefix: /}
        YAML

      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should eq(0), result.output + result.error
      result.output.should contain("Removed swagger/openapi.json (no operations)")
      File.exists?(root / "swagger/openapi.json").should be_false
      File.exists?(root / "swagger/openapi.zh.json").should be_false
      OpenAPITaskSpec.cobo(root, ["openapi", "--check"]).exit_code.should eq(0)

      v1 = JSON.parse(File.read(root / "swagger/openapi.v1.json"))
      v2 = JSON.parse(File.read(root / "swagger/openapi.v2.json"))
      rest = JSON.parse(File.read(root / "swagger/openapi.rest.json"))
      v1["info"].should eq(JSON.parse(%({"title":"Blog API","version":"1.9.0","description":"Blog interfaces"})))
      v2["info"]["title"].should eq("Blog API V2")
      v1["servers"][0]["url"].should eq("https://api.example.com")
      v2["servers"][0]["url"].should eq("https://v2.example.com")
      rest["paths"].as_h.keys.should contain("/posts")

      show1 = v1["paths"]["/v1/posts/{id}"]["get"]
      show2 = v2["paths"]["/v2/posts/{id}"]["get"]
      show1["tags"].should eq(JSON.parse(%(["V1/Posts"])))
      rest["paths"]["/posts"]["post"]["tags"].should eq(JSON.parse(%(["Posts"])))
      show1["responses"]["200"]["content"]["application/json"]["schema"]["$ref"].should eq("#/components/schemas/ShowResponse")
      show2["responses"]["200"]["content"]["application/json"]["schema"]["$ref"].should eq("#/components/schemas/ShowResponse")
      v1["components"]["schemas"]["ShowResponse"]["properties"]["title"]["description"].should eq("v1 title")
      v2["components"]["schemas"]["ShowResponse"]["properties"]["title"]["description"].should eq("v2 title")
      v1["components"]["schemas"]["Error"]["properties"].as_h.keys.should eq(["v1_error"])
      v2["components"]["schemas"]["Error"]["properties"].as_h.keys.should eq(["v2_error"])
      show1["responses"].as_h.keys.should eq(["200", "404", "401"])
      show2["responses"].as_h.keys.should eq(["200", "404"])
      show1["parameters"].as_a.map(&.["name"].as_s).should eq(["id", "X-Client-Version"])
      show2["parameters"].as_a.map(&.["name"].as_s).should eq(["id", "X-Signature"])

      explained = OpenAPITaskSpec.cobo(root, ["openapi", "--explain", "v2.posts.show"])
      explained.output.should contain("tags: V2/Posts (convention: parent modules)")
      explained.output.should contain("header X-Signature (documents.v2 in config/openapi/openapi.yml)")

      OpenAPITaskSpec.cobo(root, ["openapi", "--extract", "zh"]).exit_code.should eq(0)
      entries = YAML.parse(File.read(root / "config/openapi/locales/zh.yml"))
      entries["v1.ShowResponse.title"]["source"].should eq("v1 title")
      entries["v2.ShowResponse.title"]["source"].should eq("v2 title")
      entries["v2.headers.X-Signature"]["source"].should eq("Signature")
      entries["rest.CreatePost.title"]["source"].should eq("Title, unique per author")
    end
  end

  it "documents Jbuilder templates when the default engine is another one" do
    Runcobo::Tasks.temporary_directory("openapi-water-") do |root|
      OpenAPITaskSpec.project(root)
      app = root / "src/app.cr"
      File.write(app, File.read(app).sub(%(require "runcobo"\n), %(require "runcobo"\nRuncobo.views "src/views", engine: :water\n)))
      {"users/show", "posts/show_post", "posts/create_post"}.each do |name|
        action = root / "src/actions/#{name}.cr"
        File.write(action, File.read(action)
          .sub("    render\n", "    render engine: :jbuilder\n").sub("status_code: 201", "status_code: 201, engine: :jbuilder"))
      end
      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should eq(0), result.output + result.error
      paths = JSON.parse(File.read(root / "swagger/openapi.json"))["paths"]
      paths["/posts"]["post"]["responses"]["201"]["content"]["application/json"]["schema"]["$ref"].should eq("#/components/schemas/CreatePostResponse")
    end
  end

  it "checks uploads and strict validation of each action in a shared class by itself" do
    Runcobo::Tasks.temporary_directory("openapi-group-") do |root|
      OpenAPITaskSpec.project(root)
      group = root / "src/actions/albums.cr"
      File.write(group, <<-CRYSTAL)
        class Albums < BaseAction
          post "/albums", :create_album do
            validate(AlbumContract, strict: true)
            upload("cover")
            render_empty status_code: 204
          end

          openapi :create_album do
            request AlbumContract
            file :cover
            response 204
          end

          put "/albums", :replace_album do
            validate(AlbumContract)
            render_empty status_code: 204
          end

          openapi :replace_album do
            request AlbumContract
            response 204
          end
        end
        CRYSTAL
      Dir.mkdir(root / "src/contracts/albums")
      File.write(root / "src/contracts/albums/album_contract.cr", <<-CRYSTAL)
        class Albums::AlbumContract < RequestValidation::Contract
          schema do
            required :title, String
          end
        end
        CRYSTAL

      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should eq(0), result.output + result.error
      explained = OpenAPITaskSpec.cobo(root, ["openapi", "--explain", "albums.createAlbum"])
      explained.output.should contain("albums.createAlbum  POST /albums  Albums::CreateAlbum (src/actions/albums.cr)")
      explained.output.should contain("additionalProperties: false")
      explained = OpenAPITaskSpec.cobo(root, ["openapi", "--explain", "albums.replaceAlbum"])
      explained.output.should_not contain("additionalProperties: false")

      File.write(group, File.read(group).sub("validate(AlbumContract)\n", %(validate(AlbumContract)\n    upload("back")\n)))
      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should_not eq(0)
      result.error.should contain(%(src/actions/albums.cr:16: upload("back") has no file declaration; add file :back))
      result.error.should_not contain(%(upload("cover")))
    end
  end

  it "documents no route that has no action" do
    Runcobo::Tasks.temporary_directory("openapi-nameless-") do |root|
      OpenAPITaskSpec.project(root)
      File.write(root / "src/actions/health.cr", "class Health < BaseAction\n  get \"/up\"\nend\n")
      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should_not eq(0)
      result.error.should contain("Health has a route but no action")
      File.exists?(root / "swagger/openapi.json").should be_false
    end
  end

  it "fails with the file, line and a fix when declarations disagree with the code" do
    Runcobo::Tasks.temporary_directory("openapi-broken-") do |root|
      OpenAPITaskSpec.project(root)
      template = root / "src/views/posts/create_post.jbuilder"
      File.write(template, File.read(template).sub("field :title, String", "field :titel, String"))
      action = root / "src/actions/uploads/image.cr"
      File.write(action, File.read(action).sub(%(photos = uploads("photos")), %(photos = uploads("pictures"))))
      contract = root / "src/contracts/posts/create_post_contract.cr"
      File.write(contract, File.read(contract).sub(%(eg: "published"), %(eg: "archived")))
      feed = root / "src/actions/feed.cr"
      File.write(feed, File.read(feed).sub("    response 200,", "    document :nope\n    response 200,"))
      result = OpenAPITaskSpec.cobo(root, ["openapi"])
      result.exit_code.should_not eq(0)
      result.error.should contain("src/actions/feed.cr:8: document :nope is not under documents in config/openapi/openapi.yml")
      result.error.should contain("src/views/posts/create_post.jbuilder:7: field :titel is declared, but the template never writes json.titel; did you mean title?")
      result.error.should contain(%(src/actions/uploads/image.cr:6: uploads("pictures") has no file declaration; add file :pictures, Array))
      result.error.should contain(%(file :photos is declared, but src/actions/uploads/image.cr never calls upload("photos")))
      result.error.should contain(%(src/contracts/posts/create_post_contract.cr:23: eg: "archived" does not fit status))
      File.exists?(root / "swagger/openapi.json").should be_false
    end
  end
end

describe "OpenAPI checks in tests" do
  it "fails the run when requests or responses differ from the declarations" do
    Runcobo::Tasks.temporary_directory("openapi-tests-") do |root|
      OpenAPITaskSpec.project(root)
      result = Runcobo::Tasks::Runner.new.run("crystal", ["spec", "-Druncobo_test", "spec/checks.cr"],
        chdir: root, capture: true, check: false)
      output = result.output + result.error
      result.exit_code.should_not eq(0), output
      output.should contain("5 examples, 0 failures")
      output.should contain("OpenAPI declarations do not match what the tests did (4):")
      output.should contain("rejects a mismatching body: GET /users/1 (Users::Show): users/show.jbuilder: name should be string, got integer 1")
      output.should contain("rejects a field in the wrong place: POST /posts (Posts::CreatePost): dry_run should be in query, but the test sent it in the body")
      output.should contain("rejects an undeclared status: DELETE /posts/1 (Posts::DeletePost): responded 204, which is not declared")
      output.should contain("rejects an undeclared file: PUT /uploads/image (Uploads::Image): the request uploads extra, which has no file declaration")
      output.should_not contain("accepts a documented exchange:")

      passing = Runcobo::Tasks::Runner.new.run("crystal", ["spec", "spec/checks.cr"], chdir: root, capture: true, check: false)
      passing.exit_code.should eq(0), passing.output + passing.error
    end
  end
end

describe "Swagger UI" do
  it "serves /docs in every build while OpenAPI is on" do
    Runcobo::Tasks.temporary_directory("openapi-docs-") do |root|
      OpenAPITaskSpec.project(root)
      OpenAPITaskSpec.cobo(root, ["openapi"]).exit_code.should eq(0)
      # Every build serves /docs, a release build included.
      result = Runcobo::Tasks::Runner.new.run("crystal", ["spec", "spec/docs.cr"], chdir: root, capture: true, check: false)
      result.exit_code.should eq(0), result.output + result.error
    end
  end

  it "saves the assets with --vendor-ui" do
    Runcobo::Tasks.temporary_directory("openapi-vendor-") do |root|
      server = HTTP::Server.new do |context|
        context.response.print("asset #{context.request.path}")
      end
      address = server.bind_unused_port
      spawn { server.listen }
      Runcobo::Commands::OpenAPI.vendor_ui(root, "http://#{address}/dist/").should eq(0)
      File.read(root / "swagger/ui/swagger-ui-bundle.js").should eq("asset /dist/swagger-ui-bundle.js")
      File.read(root / "swagger/ui/swagger-ui.css").should eq("asset /dist/swagger-ui.css")
      server.close
    end
  end
end
