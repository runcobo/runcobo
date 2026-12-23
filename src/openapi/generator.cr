require "json"
require "levenshtein"
require "http/status"
require "./config"
require "./report"
require "./schema_check"
require "./translations"
require "./version"

module Runcobo::OpenAPI
  # One action as the generator sees it: its declaration, its conventional contract and
  # the file of its `call`, with its lines when it shares the file with other actions.
  struct ActionSource
    getter declaration : ActionDeclaration
    getter convention_contract : RequestValidation::Contract.class | Nil
    getter source_file : String?
    getter source_lines : Range(Int32, Int32)?

    def initialize(@declaration : ActionDeclaration, @convention_contract : RequestValidation::Contract.class | Nil,
                   @source_file : String? = nil, @source_lines : Range(Int32, Int32)? = nil)
    end

    # The action's code as `{line, line number}`; nil when its file can't be read.
    def code : Array({String, Int32})?
      file = @source_file || return
      lines = (File.read_lines(file) rescue return).map_with_index(1) { |line, number| {line, number} }
      range = @source_lines
      range ? lines.select { |_, number| range.includes?(number) } : lines
    end
  end

  # What tests check a request and its response against, for one route.
  struct OperationInfo
    getter action : String
    getter method : String
    getter url : String
    getter contract : RequestValidation::Contract.class | Nil
    # Documented location of each contract field: path, query or body.
    getter locations : Hash(String, String)
    # Declared files; true for `file :name, Array`.
    getter files : Hash(String, Bool)
    getter statuses : Array(Int32)

    def initialize(@action : String, @method : String, @url : String, @contract : RequestValidation::Contract.class | Nil,
                   @locations : Hash(String, String), @files : Hash(String, Bool), @statuses : Array(Int32))
    end
  end

  # Builds an OpenAPI 3.1 document from routes, action and contract declarations,
  # contract metadata and the `openapi` blocks of jbuilder templates, and checks that
  # the declarations agree with the code.
  class Generator
    alias Schema = Hash(String, JSON::Any)

    SCALARS = {
      "String"  => {"type" => "string"},
      "Bool"    => {"type" => "boolean"},
      "Int32"   => {"type" => "integer", "format" => "int32"},
      "Int64"   => {"type" => "integer", "format" => "int64"},
      "Float64" => {"type" => "number", "format" => "double"},
      "Time"    => {"type" => "string", "format" => "date-time"},
    }
    PLACEHOLDERS = {
      "string"  => JSON::Any.new("string"),
      "integer" => JSON::Any.new(0_i64),
      "number"  => JSON::Any.new(0.0),
      "boolean" => JSON::Any.new(true),
    }
    COMMON_FIELDS = {
      "id"         => "ID",
      "created_at" => "Created at",
      "updated_at" => "Updated at",
    }
    VALIDATION_CODES = %w(missing null_not_allowed invalid_type multiple_values unexpected_key invalid_key invalid_json
      expected_object filled min_size max_size size gt gteq lt lteq enum)
    TEMPLATE_FIELD_OPTIONS = %w(optional nullable desc eg enum ext)
    # Component references are written with a placeholder key first and renamed once
    # every used component is known, so names only gain prefixes when they collide.
    REF_PREFIX  = "#/components/schemas/"
    PLACEHOLDER = "\u0000"

    MISSING_DESCRIPTION = "fields without desc"
    MISSING_EXAMPLE     = "fields without eg"
    VARIANTS            = "fields with several descriptions (allow them with allow_variants in #{Config::PATH})"
    UNDOCUMENTED        = "responses whose template has no openapi block"

    getter operations = 0
    getter report : Report
    getter explanations = {} of String => Array(String)
    getter operation_infos = [] of OperationInfo
    getter config : Config
    # Final component names by key, once `document` ran.
    getter names = {} of String => String
    # The operationId of each route, `"GET /posts"` => `"posts.listPosts"`.
    getter ids = {} of String => String
    # Translatable texts, once `document` ran.
    getter texts = [] of TextEntry
    @templates : Hash(String, Jbuilder::OpenAPI::Template)
    @sources = {} of Tuple(String, String) => Tuple(String?, Hash(String, JSON::Any)?)

    # With `split`, only the routes of `document_name` (nil for the main document) are
    # written, with that document's settings and component names of its own;
    # `known_ids` keeps operationIds the same as in the checked run, `known_names` are
    # the component names of the document's default-language run, which translation
    # keys need before this run names its components, and `translations` replaces
    # default-language texts. Without it, every route is checked with the
    # settings of the document it belongs to.
    def initialize(@root : Path, @config : Config, @actions : Hash(String, ActionSource),
                   templates : Array(Jbuilder::OpenAPI::Template), @routes : Array(Runcobo::Route),
                   @view_root : String?, *, @report : Report = Report.new, @split : Bool = false,
                   @document_name : String? = nil, @known_ids : Hash(String, String)? = nil,
                   @known_names : Hash(String, String)? = nil, @translations : Translations::Table? = nil)
      @settings = @document_name.try { |name| @config.document?(name) } || @config.documents.first
      @templates = templates.to_h { |template| {template.path, template} }
      @components = {} of String => JSON::Any
      @component_names = {} of String => Tuple(String, String, String)
      @operation_ids = Hash(String, Int32).new(0)
      @checked = Set(String).new
      @descriptions = {} of String => Hash(String, Array(String))
      @undeclared = {} of String => Array(String)
      @explain = [] of String
    end

    # Writes the documents, checks them against the committed files, prints where each
    # part of one operation comes from, or adds missing translations.
    def self.run(root : Path, actions : Hash(String, ActionSource), templates : Array(Jbuilder::OpenAPI::Template),
                 routes : Array(Runcobo::Route), view_root : String?, mode : String = "write", argument : String? = nil) : Nil
      config = Config.load(root)
      tables = Translations.load(root, config)
      generator = new(root, config, actions, templates, routes, view_root)
      generator.document
      report = generator.report
      case mode
      when "explain"
        lines = generator.explanations[argument.not_nil!]? || begin
          STDERR.puts "No operation #{argument}; operations: #{generator.explanations.keys.sort.join(", ")}"
          exit 1
        end
        puts lines.join("\n")
        return
      end
      defaults = config.documents.map do |document_config|
        split = new(root, config, actions, templates, routes, view_root, split: true,
          document_name: document_config.name, known_ids: generator.ids)
        split.document
        split
      end
      texts = defaults.flat_map(&.texts)
      if mode == "extract"
        locale = argument.not_nil!
        unless config.locales[1..].includes?(locale)
          raise Error.new("#{locale} is not a translated locale; add it to locales in #{Config::PATH} after #{config.locale}")
        end
        added = Translations.extract(root, locale, texts, tables[locale])
        puts "Added #{added} entries to #{Translations.path(locale)}"
        return
      end
      Translations.check(report, texts, tables)
      report.print(STDERR, config.strict?)
      exit 1 if report.failed?(config.strict?)
      outputs, skipped = documents(root, config, actions, templates, routes, view_root, generator, defaults, tables)
      if mode == "check"
        stale = outputs.keys.reject { |path| File.file?(root / path) && File.read(root / path) == outputs[path][0] }
        stale += skipped.select { |path| File.file?(root / path) }
        unless stale.empty?
          STDERR.puts "#{stale.join(", ")} #{stale.size == 1 ? "is" : "are"} out of date; run cobo openapi and commit the result"
          exit 1
        end
        outputs.each { |path, (_, count)| puts "#{path} is up to date (#{count} operations)" }
      else
        outputs.each do |path, (content, count)|
          Dir.mkdir_p((root / path).parent)
          File.write(root / path, content)
          puts "Wrote #{path} (#{count} operations)"
        end
        skipped.each do |path|
          next unless File.file?(root / path)
          File.delete(root / path)
          puts "Removed #{path} (no operations)"
        end
      end
    rescue error : Error
      STDERR.puts error.message
      exit 1
    end

    # Every document in every locale, serialized, with its operation count; and the
    # files of the main document, which isn't written when every operation went to
    # another document.
    def self.documents(root : Path, config : Config, actions : Hash(String, ActionSource),
                       templates : Array(Jbuilder::OpenAPI::Template), routes : Array(Runcobo::Route),
                       view_root : String?, checked : Generator, defaults : Array(Generator),
                       tables : Hash(String, Translations::Table)) : {Hash(String, Tuple(String, Int32)), Array(String)}
      outputs = {} of String => Tuple(String, Int32)
      skipped = [] of String
      config.documents.each_with_index do |document_config, index|
        config.locales.each do |locale|
          path = document_config.output_for(locale, config.locale)
          generator = new(root, config, actions, templates, routes, view_root, split: true,
            document_name: document_config.name, known_ids: checked.ids, known_names: defaults[index].names,
            translations: locale == config.locale ? nil : tables[locale])
          document = generator.document
          if document_config.name.nil? && generator.operations == 0 && config.documents.size > 1
            skipped << path
            next
          end
          document = Version.downgrade(document) if config.version == "3.0.3"
          content = config.format == "yaml" ? document.to_yaml : document.to_pretty_json + "\n"
          outputs[path] = {content, generator.operations}
        end
      end
      {outputs, skipped}
    end

    def document : JSON::Any
      paths = {} of String => JSON::Any
      @routes.each do |route|
        next if route.method == "WS"
        source = @actions[route.action]? || next
        next if hidden?(route.action, source.declaration)
        document_name = document_for(route, source.declaration)
        next if @split && document_name != @document_name
        @settings = @config.document?(document_name || "") || @config.documents.first unless @split
        path = route.url.gsub(/[:*]([A-Za-z_][A-Za-z0-9_]*)/) { "{#{$1}}" }
        item = paths[path]?.try(&.as_h) || {} of String => JSON::Any
        item[route.method.downcase] = JSON::Any.new(operation(route, source))
        paths[path] = JSON::Any.new(item)
        @operations += 1
      end
      @settings = @document_name.try { |name| @config.document?(name) } || @config.documents.first
      @templates.each_value { |template| check_template(template) }
      @descriptions.each do |name, variants|
        next if variants.size < 2 || @config.allow_variants.includes?(name)
        @report.list(VARIANTS, "#{name}: " + variants.map { |text, locations| "#{text.inspect} (#{locations.first}#{locations.size > 1 ? " and #{locations.size - 1} more" : ""})" }.join(", "))
      end
      unless @undeclared.empty?
        @report.note("#{@undeclared.size} templates write fields their openapi block does not declare; cobo openapi --explain OPERATION lists them")
      end
      info = @settings.info.as_h.dup
      info["title"] = text("=info", "title", info["title"]).not_nil!
      info["description"]?.try { |description| info["description"] = text("=info", "description", description).not_nil! }
      document = {"openapi" => any("3.1.0"), "info" => JSON::Any.new(info)} of String => JSON::Any
      @settings.servers.try { |servers| document["servers"] = servers }
      document["security"] = security(@config.security) unless @config.security.empty?
      @config.tags.try do |tags|
        document["tags"] = JSON::Any.new(tags.as_a.map do |tag|
          hash = tag.as_h.dup
          if (name = hash["name"]?.try(&.as_s?)) && (description = hash["description"]?)
            hash["description"] = text("=tags", name, description).not_nil!
          end
          JSON::Any.new(hash)
        end)
      end
      document["paths"] = JSON::Any.new(paths)
      components = {} of String => JSON::Any
      components["schemas"] = JSON::Any.new(@components) unless @components.empty?
      @config.security_schemes.try { |schemes| components["securitySchemes"] = schemes }
      document["components"] = JSON::Any.new(components) unless components.empty?
      result = rename(JSON::Any.new(document))
      seen = Set(String).new
      @sources.each do |(scope, path), (source, meanings)|
        key = key_for(scope, path) || next
        next unless seen.add?(key)
        @texts << TextEntry.new(key, source, meanings.try(&.to_h { |value, meaning| {value, meaning.as_s? || meaning.to_s} }))
      end
      @config.apifox? ? apifox_orders(result) : result
    end

    # The document a route belongs to: `document :name`, else the longest matching
    # prefix under `documents`, else the main document (nil).
    private def document_for(route : Runcobo::Route, declaration : ActionDeclaration) : String?
      return declaration.document if declaration.document
      @config.documents.select { |document| document.prefix.try { |prefix| route.url == prefix || route.url.starts_with?(prefix.rchop('/') + "/") } }
        .max_by? { |document| document.prefix.not_nil!.size }.try(&.name)
    end

    # The translation key of a text: component name (or a fixed namespace after `=`) and
    # the field path.
    # Keys of a listed document start with its name: `admin.User.name`.
    private def key_for(scope : String, path : String) : String?
      base = scope.starts_with?('=') ? scope.lchop('=') : (@known_names.try(&.[scope]?) || @names[scope]?)
      base = "#{@document_name}.#{base}" if base && @document_name
      base ? (path.empty? ? base : "#{base}.#{path}") : nil
    end

    # Records a default-language text and returns its translation when there is one.
    private def text(scope : String, path : String, source : JSON::Any?) : JSON::Any?
      value = source.try(&.as_s?)
      return source if value.nil? || value.empty?
      current = @sources[{scope, path}]?
      @sources[{scope, path}] = {value, current.try(&.[1])}
      translation(scope, path, value).try(&.text).try { |translated| translated.empty? ? nil : any(translated) } || source
    end

    private def translation(scope : String, path : String, source : String?) : Translation?
      table = @translations || return
      key = key_for(scope, path) || return
      entry = table[key]? || return
      entry.source == source ? entry : nil
    end

    # Records enum meanings with the field's text and returns them translated.
    private def translated_meanings(scope : String, path : String, meanings : Hash(String, JSON::Any)) : Hash(String, JSON::Any)
      current = @sources[{scope, path}]?
      @sources[{scope, path}] = {current.try(&.[0]), meanings}
      source = current.try(&.[0])
      translated = translation(scope, path, source).try(&.meanings) || return meanings
      meanings.to_h { |value, meaning| {value, translated[value]?.try { |text| text.empty? ? nil : any(text) } || meaning} }
    end

    # A field's example, replaced by the translation's `eg:` when it has one.
    private def translated_example(scope : String, path : String, example : JSON::Any) : JSON::Any
      source = @sources[{scope, path}]?.try(&.[0])
      translation(scope, path, source).try(&.example) || example
    end

    # Registers the component of a template's `openapi` block even when no response
    # uses it, so tests can check every rendered template. Call before `document`.
    def register_template(path : String) : String?
      template = @templates[path]? || return
      template.declaration ? template_component(template) : nil
    end

    # The final component name of a key from `register_template`, once `document` ran.
    def component_name(key : String) : String?
      @names[key]?
    end

    private def hidden?(name : String, declaration : ActionDeclaration) : Bool
      return true if declaration.hidden? || name == "Runcobo::Healthcheck"
      key = template_key(name, name.split("::").last.underscore)
      !@templates.has_key?(key) && !!@view_root.try { |root| File.file?(@root / root / "#{key}.water") }
    end

    private def operation(route : Runcobo::Route, source : ActionSource) : Schema
      declaration = source.declaration
      name = route.action
      block = declaration.file.try { |file| "#{relative(file)}:#{declaration.line}" }
      contract = declaration.request_declared? ? declaration.request_contract : source.convention_contract
      operation = {} of String => JSON::Any
      segments = name.split("::")
      id = @known_ids.try(&.["#{route.method} #{route.url}"]?) || operation_id(declaration.operation_id || default_operation_id(segments))
      @ids["#{route.method} #{route.url}"] = id
      scope = "=operations.#{id}"
      if (written_document = declaration.document) && !@config.document?(written_document)
        @report.fail(block, "document :#{written_document} is not under documents in #{Config::PATH}")
      end
      @explain = [] of String
      @explanations[id] = @explain
      @explain << "#{id}  #{route.method} #{route.url}  #{name}#{source.source_file.try { |file| " (#{relative(file)})" }}"
      if segments.size > 1
        tag = segments[0...-1].join("/")
        operation["tags"] = any([tag])
        @explain << "  tags: #{tag} (convention: parent modules)"
      end
      operation["summary"] = text(scope, "", any(declaration.summary || humanize(segments.last))).not_nil!
      @explain << "  summary: #{operation["summary"]} (#{declaration.summary ? "openapi block #{block}" : "convention: class name"})"
      operation["description"] = text(scope, "desc", any(declaration.desc.not_nil!)).not_nil! if declaration.desc
      operation["operationId"] = any(id)
      @explain << "  operationId: #{id} (#{declaration.operation_id ? "operation_id in #{block}" : "convention: class name"})"
      if (written = declaration.operation_id) && written == default_operation_id(segments)
        @report.fail(block, "operation_id #{written.inspect} is what the convention gives; remove it")
      end
      operation["deprecated"] = any(true) if declaration.deprecated?
      operation["security"] = security(declaration.security.not_nil!) if declaration.security
      if declaration.request_declared?
        @explain << "  contract: #{contract || "none"} (request in #{block})"
        if (requested = declaration.request_contract) && requested.name == source.convention_contract.try(&.name)
          @report.fail(block, "request #{declaration.request_contract} is the contract the convention gives; remove it")
        end
      elsif contract
        @explain << "  contract: #{contract} (convention: #{name}Contract)"
      end
      parameters, body = request(route, name, source, contract, scope)
      operation["parameters"] = JSON::Any.new(parameters) unless parameters.empty?
      operation["requestBody"] = JSON::Any.new(body) if body
      authenticated = !(declaration.security || @config.security).empty?
      responses = responses(name, declaration, !contract.nil?, authenticated, scope)
      operation["responses"] = JSON::Any.new(responses)
      if @config.apifox? && segments.size > 1
        operation["x-apifox-folder"] = any(segments[0...-1].join("/"))
      end
      declaration.ext.each { |key, value| operation[key] = value }
      check_uploads(name, source)
      template = template_key(name, segments.last.underscore)
      @templates[template]?.try { |found| check_template(found) }
      if undeclared = @undeclared[template]?
        @explain << "  undeclared fields of #{template}.jbuilder: #{undeclared.join(", ")}"
      end
      locations = {} of String => String
      parameters.each { |parameter| locations[parameter["name"].as_s] = parameter["in"].as_s unless parameter["in"] == "header" }
      contract.try &.fields.each { |field| locations[field.name] ||= "body" }
      @operation_infos << OperationInfo.new(name, route.method, route.url, contract, locations,
        declaration.files.to_h { |file| {file.name, file.array?} }, responses.keys.map(&.to_i))
      operation
    end

    # Parameters by location, and the request body for body fields and files.
    private def request(route : Runcobo::Route, name : String, source : ActionSource,
                        contract : RequestValidation::Contract.class | Nil, operation_scope : String) : {Array(JSON::Any), Schema?}
      declaration = source.declaration
      route_params = route.url.scan(/[:*]([A-Za-z_][A-Za-z0-9_]*)/).map(&.[1])
      body_method = %w(POST PUT PATCH).includes?(route.method)
      parameters = [] of JSON::Any
      body_fields = [] of RequestValidation::FieldMetadata
      docs = {} of String => ContractField
      scope = contract ? contract_key(contract) : "#{operation_scope}.files"
      if contract
        check_contract(contract)
        @component_names[scope] ||= contract_names(contract.name)
        docs = contract_docs(contract)
        contract.fields.each do |field|
          doc = docs[field.name]?
          default = route_params.includes?(field.name) ? "path" : (body_method ? "body" : "query")
          written = doc.try(&.options["in"]?).try(&.as_s)
          location = written || default
          where = doc.try { |doc| contract_location(contract, doc) }
          if written == default
            @report.fail(where, "in: :#{written} is where the convention puts #{field.name} for #{route.method} #{route.url}; remove it")
          end
          if location == "path" && !route_params.includes?(field.name)
            @report.fail(where, "#{field.name} is declared in: :path, but the route #{route.url} has no :#{field.name}")
          end
          @explain << "  #{field.name}: #{location} (#{written ? "in: in #{where}" : convention_location(default, route.method)})"
          if location == "body"
            body_fields << field
          else
            parameters << JSON::Any.new(parameter(field, doc, location, scope))
          end
        end
      end
      route_params.each do |param|
        next if contract && contract.fields.any? { |field| field.name == param }
        @report.note("#{name}: route parameter :#{param} of #{route.url} has no field in #{contract}") if contract
        parameters << JSON::Any.new({"name" => any(param), "in" => any("path"), "required" => any(true), "schema" => any({"type" => "string"})} of String => JSON::Any)
      end
      action_file = declaration.file.try { |file| relative(file) }
      (@settings.headers.map { |header| {header["name"].as_s, header, @settings.source} } +
        declaration.headers.map { |header| {header.name, header.options, "#{action_file}:#{header.line}"} }).each do |header_name, options, where|
        parameter = {"name" => any(header_name), "in" => any("header")} of String => JSON::Any
        parameter["required"] = any(true) if options["required"]?.try(&.as_bool?)
        parameter["description"] = text("=headers", header_name, options["desc"]).not_nil! if options["desc"]?
        parameter["example"] = translated_example("=headers", header_name, options["eg"]) if options["eg"]?
        parameter["schema"] = any({"type" => "string"})
        extensions(parameter, options)
        parameters << JSON::Any.new(parameter)
        @report.list(MISSING_DESCRIPTION, "#{where}: header #{header_name}") unless options["desc"]?
        @report.list(MISSING_EXAMPLE, "#{where}: header #{header_name}") unless options["eg"]?
        @explain << "  header #{header_name} (#{where})"
      end
      return {parameters, nil} if body_fields.empty? && declaration.files.empty?
      strict = !!(contract && strict_source?(source, contract))
      schema = object_schema(body_fields, docs, scope, strict: strict)
      @explain << "  additionalProperties: false (validate(..., strict: true) in #{source.source_file.try { |file| relative(file) }})" if strict
      properties = schema["properties"]?.try(&.as_h) || {} of String => JSON::Any
      required = schema["required"]?.try(&.as_a) || [] of JSON::Any
      encoding = {} of String => JSON::Any
      example = contract_example(body_fields, docs, scope)
      declaration.files.each do |file|
        where = "#{action_file}:#{file.line}"
        properties[file.name] = JSON::Any.new(file_schema(file, scope))
        required << any(file.name) unless file.options["optional"]?.try(&.as_bool?)
        if types = file.options["content_types"]?
          encoding[file.name] = any({"contentType" => types.as_a.map(&.as_s).join(", ")})
        end
        @report.list(MISSING_DESCRIPTION, "#{where}: file #{file.name}") unless file.options["desc"]?
        @report.list(MISSING_EXAMPLE, "#{where}: file #{file.name}") unless file.options["eg"]?
        file_example = file.options["eg"]?.try { |eg| translated_example(scope, file.name, eg) } || any("file")
        example[file.name] = file.array? ? any([file_example]) : file_example
        @explain << "  #{file.name}: body file (file in #{where})"
      end
      schema["properties"] = JSON::Any.new(properties)
      required.empty? ? schema.delete("required") : (schema["required"] = JSON::Any.new(required))
      schema_value = JSON::Any.new(contract ? ref(component(contract_key(contract), schema)) : schema)
      content = {} of String => JSON::Any
      if declaration.files.empty?
        (declaration.consumes || ["application/json"]).each do |type|
          content[type] = any({"schema" => schema_value, "example" => JSON::Any.new(example)})
        end
      else
        if declaration.consumes
          @report.fail("#{action_file}:#{declaration.line}", "actions with file use multipart/form-data already; remove consumes")
        end
        multipart = {"schema" => schema_value, "example" => JSON::Any.new(example)} of String => JSON::Any
        multipart["encoding"] = JSON::Any.new(encoding) unless encoding.empty?
        content["multipart/form-data"] = JSON::Any.new(multipart)
      end
      body = {"content" => JSON::Any.new(content)} of String => JSON::Any
      body["required"] = any(true) unless required.empty?
      {parameters, body}
    end

    private def convention_location(location : String, method : String) : String
      location == "path" ? "convention: route parameter" : "convention: #{method} → #{location}"
    end

    private def parameter(field : RequestValidation::FieldMetadata, doc : ContractField?, location : String, scope : String) : Schema
      parameter = {"name" => any(field.name), "in" => any(location)} of String => JSON::Any
      parameter["required"] = any(true) if location == "path" || field.required?
      description = text(scope, field.name, doc.try(&.options["desc"]?) || common_description(field.name))
      parameter["description"] = description if description
      parameter["example"] = translated_example(scope, field.name, doc.not_nil!.options["eg"]) if doc && doc.options["eg"]?
      parameter["schema"] = JSON::Any.new(field_type_schema(field, doc, scope))
      if field.array?
        parameter["style"] = any("form")
        parameter["explode"] = any(true)
      end
      extensions(parameter, doc.try(&.options))
      parameter
    end

    private def object_schema(fields : Array(RequestValidation::FieldMetadata), docs : Hash(String, ContractField), scope : String, *, strict : Bool = false) : Schema
      properties = {} of String => JSON::Any
      required = [] of JSON::Any
      fields.each do |field|
        properties[field.name] = JSON::Any.new(contract_field_schema(field, docs[field.name]?, scope))
        required << any(field.name) if field.required?
      end
      schema = {"type" => any("object"), "properties" => JSON::Any.new(properties)} of String => JSON::Any
      schema["required"] = JSON::Any.new(required) unless required.empty?
      schema["additionalProperties"] = any(false) if strict
      schema
    end

    private def contract_field_schema(field : RequestValidation::FieldMetadata, doc : ContractField?, scope : String) : Schema
      description = text(scope, field.name, doc.try(&.options["desc"]?) || common_description(field.name))
      schema = field_type_schema(field, doc, scope)
      schema["description"] = description if description
      schema["example"] = translated_example(scope, field.name, doc.not_nil!.options["eg"]) if doc && doc.options["eg"]?
      extensions(schema, doc.try(&.options))
      schema
    end

    # Type and constraints of a contract field, following the request_validation metadata.
    private def field_type_schema(field : RequestValidation::FieldMetadata, doc : ContractField? = nil, scope : String? = nil) : Schema
      item = if contract = field.contract
               ref(contract_component(contract))
             elsif field.type == "JSON::Any"
               {} of String => JSON::Any
             else
               SCALARS[field.type].transform_values { |value| any(value) }
             end
      if field.array?
        schema = {"type" => any("array"), "items" => JSON::Any.new(item)} of String => JSON::Any
        schema["minItems"] = any(1) if field.filled?
        schema["minItems"] = any(field.min_size.not_nil!) if field.min_size
        schema["maxItems"] = any(field.max_size.not_nil!) if field.max_size
        if size = field.size
          schema["minItems"] = any(size)
          schema["maxItems"] = any(size)
        end
      else
        schema = item
        if field.type == "String"
          schema["minLength"] = any(1) if field.filled?
          schema["minLength"] = any(field.min_size.not_nil!) if field.min_size
          schema["maxLength"] = any(field.max_size.not_nil!) if field.max_size
          if size = field.size
            schema["minLength"] = any(size)
            schema["maxLength"] = any(size)
          end
          if values = field.allowed_values
            schema["enum"] = any(values)
            if (meanings = doc.try(&.options["enum"]?).try(&.as_h?)) && scope
              meanings = translated_meanings(scope, field.name, meanings)
              schema["x-apifox-enum"] = apifox_enum(values.map { |value| any(value) }, meanings) if @config.apifox?
            end
          end
        end
        schema["minimum"] = any(field.gteq.not_nil!) if field.gteq
        schema["maximum"] = any(field.lteq.not_nil!) if field.lteq
        schema["exclusiveMinimum"] = any(field.gt.not_nil!) if field.gt
        schema["exclusiveMaximum"] = any(field.lt.not_nil!) if field.lt
      end
      field.nullable? ? nullable(schema) : schema
    end

    private def apifox_enum(values : Array(JSON::Any), meanings : Hash(String, JSON::Any)) : JSON::Any
      any(values.map { |value| {"value" => value, "name" => meanings[value.as_s? || value.to_json]? || any(""), "description" => any("")} })
    end

    private def contract_example(fields : Array(RequestValidation::FieldMetadata), docs : Hash(String, ContractField), scope : String) : Schema
      fields.to_h { |field| {field.name, contract_field_example(field, docs[field.name]?, scope)} }
    end

    private def contract_field_example(field : RequestValidation::FieldMetadata, doc : ContractField?, scope : String, depth = 0) : JSON::Any
      if example = doc.try(&.options["eg"]?)
        return translated_example(scope, field.name, example)
      end
      item = if (contract = field.contract) && depth < 8
               JSON::Any.new(contract.fields.to_h { |nested| {nested.name, contract_field_example(nested, contract_docs(contract)[nested.name]?, contract_key(contract), depth + 1)} })
             elsif values = field.allowed_values
               any(values.first)
             elsif field.type == "JSON::Any" || field.contract
               JSON::Any.new({} of String => JSON::Any)
             else
               placeholder(SCALARS[field.type])
             end
      field.array? ? any([item]) : item
    end

    private def placeholder(definition : Hash(String, String)) : JSON::Any
      definition["format"]? == "date-time" ? any("2026-01-01T00:00:00Z") : PLACEHOLDERS[definition["type"]]
    end

    private def contract_component(contract : RequestValidation::Contract.class) : String
      check_contract(contract)
      key = contract_key(contract)
      @component_names[key] ||= contract_names(contract.name)
      component(key, object_schema(contract.fields, contract_docs(contract), key, strict: true))
    end

    private def contract_docs(contract : RequestValidation::Contract.class) : Hash(String, ContractField)
      contract.openapi_fields.to_h { |field| {field.name, field} }
    end

    private def contract_location(contract : RequestValidation::Contract.class, field : ContractField) : String
      "#{contract.openapi_file.try { |file| relative(file) } || contract.name}:#{field.line}"
    end

    # Checks a contract's `openapi` block against its schema, once.
    private def check_contract(contract : RequestValidation::Contract.class) : Nil
      return unless @checked.add?("contract:#{contract.name}")
      fields = contract.fields.to_h { |field| {field.name, field} }
      docs = contract_docs(contract)
      docs.each_value do |doc|
        where = contract_location(contract, doc)
        field = fields[doc.name]?
        unless field
          @report.fail(where, "field :#{doc.name} is not in the schema of #{contract.name}; #{suggest(doc.name, fields.keys)}")
          next
        end
        if meanings = doc.options["enum"]?.try(&.as_h?)
          values = field.allowed_values
          if values.nil?
            @report.fail(where, "enum: describes allowed_values, but #{doc.name} has none in schema")
          elsif meanings.keys.sort != values.sort
            @report.fail(where, "enum: keys #{meanings.keys} must match allowed_values #{values}")
          end
        end
        if (example = doc.options["eg"]?) && !field.contract
          SchemaCheck.errors(JSON::Any.new(field_type_schema(field)), example).each do |error|
            @report.fail(where, "eg: #{example.to_json} does not fit #{doc.name}: #{error.sub(/\Avalue /, "")}")
          end
        end
      end
      file = contract.openapi_file.try { |path| relative(path) } || contract.name
      contract.fields.each do |field|
        doc = docs[field.name]?
        where = doc ? contract_location(contract, doc) : file
        if text = doc.try(&.options["desc"]?).try(&.as_s?)
          record_description(field.name, text, where)
        elsif !COMMON_FIELDS.has_key?(field.name)
          @report.list(MISSING_DESCRIPTION, "#{where}: #{contract.name} #{field.name}")
        end
        unless field.contract || doc.try(&.options["eg"]?)
          @report.list(MISSING_EXAMPLE, "#{where}: #{contract.name} #{field.name}")
        end
      end
    end

    # True when the action's source validates this contract with `strict: true`.
    private def strict_source?(source : ActionSource, contract : RequestValidation::Contract.class) : Bool
      text = source.code.try(&.join('\n', &.first)) || return false
      text.scan(/\bvalidate\(\s*([A-Z][\w:]*)\s*,\s*strict:\s*true\s*\)/).any? do |match|
        written = match[1]
        written == contract.name || contract.name.ends_with?("::#{written}")
      end
    end

    # Compares the literal names of `upload` and `uploads` calls with the `file` declarations.
    private def check_uploads(name : String, source : ActionSource) : Nil
      file = source.source_file || return
      return unless @checked.add?("uploads:#{name}")
      code = source.code || return
      declaration = source.declaration
      used = {} of String => Tuple(Bool, Int32)
      dynamic = false
      code.each do |line, number|
        line.scan(/\b(uploads?)\(\s*(?:"([^"]+)"|(\S))/) do |match|
          if upload_name = match[2]?
            used[upload_name] ||= {match[1] == "uploads", number}
          else
            dynamic = true
          end
        end
      end
      return if dynamic
      declared = declaration.files.to_h { |file| {file.name, file} }
      used.each do |upload_name, (array, line)|
        where = "#{relative(file)}:#{line}"
        unless declared.has_key?(upload_name)
          @report.fail(where, "#{array ? "uploads" : "upload"}(#{upload_name.inspect}) has no file declaration; add file :#{upload_name}#{array ? ", Array" : ""} to the action's openapi block")
        end
      end
      declared.each do |upload_name, declared_file|
        next if used.has_key?(upload_name)
        @report.fail("#{declaration.file.try { |path| relative(path) }}:#{declared_file.line}", "file :#{upload_name} is declared, but #{relative(file)} never calls upload(#{upload_name.inspect}) or uploads(#{upload_name.inspect})")
      end
    end

    private def file_schema(file : FileField, scope : String) : Schema
      types = file.options["content_types"]?.try(&.as_a.map(&.as_s)) || [] of String
      single = {"type" => any("string"), "contentMediaType" => any(types.size == 1 ? types.first : "application/octet-stream")} of String => JSON::Any
      schema = file.array? ? {"type" => any("array"), "items" => JSON::Any.new(single)} of String => JSON::Any : single
      schema["description"] = text(scope, file.name, file.options["desc"]).not_nil! if file.options["desc"]?
      schema["example"] = translated_example(scope, file.name, file.options["eg"]) if file.options["eg"]?
      extensions(schema, file.options)
      schema
    end

    private def responses(name : String, declaration : ActionDeclaration, validates : Bool, authenticated : Bool, scope : String) : Schema
      responses = {} of String => JSON::Any
      declared = declaration.responses.dup
      default = template_key(name, name.split("::").last.underscore)
      action_file = declaration.file.try { |file| relative(file) }
      if @templates.has_key?(default)
        short = default.split('/').last
        if duplicate = declared.find { |response| response.status == 200 && (response.templates == [short] || response.templates == [default]) }
          @report.fail("#{action_file}:#{duplicate.line}", "response 200, :#{short} is what the convention gives for #{default}.jbuilder; remove it")
        end
        if declared.none? { |response| (200..299).includes?(response.status) }
          declared.unshift(Response.new(200, [default], Options.new, 0))
        end
      end
      declared.each do |response|
        where = response.line == 0 ? nil : "#{action_file}:#{response.line}"
        if responses.has_key?(response.status.to_s)
          @report.fail(where, "response #{response.status} is declared twice")
          next
        end
        responses[response.status.to_s] = JSON::Any.new(response_object(name, response, where, scope))
        @explain << "  response #{response.status}#{response.templates.empty? ? "" : ": #{response.templates.join(", ")}"} (#{where ? "response in #{where}" : "convention: same-name template #{default}.jbuilder"})"
      end
      if validates && !responses.has_key?("422")
        responses["422"] = JSON::Any.new(response_object(name, Response.new(422, [] of String, Options.new, 0), nil, scope))
        @explain << "  response 422 (convention: the action validates a contract)"
      end
      @settings.default_responses.each do |status, desc, when_authenticated|
        next if when_authenticated && !authenticated
        next if responses.has_key?(status.to_s)
        options = desc ? {"desc" => any(desc)} of String => JSON::Any : Options.new
        responses[status.to_s] = JSON::Any.new(response_object(name, Response.new(status, [] of String, options, 0), nil, "=responses"))
        @explain << "  response #{status} (default_responses in #{@settings.source})"
      end
      responses
    end

    private def response_object(name : String, response : Response, where : String?, scope : String) : Schema
      status = response.status
      description = response.options["desc"]?.try(&.as_s) || HTTP::Status.from_value?(status).try(&.description) || "Response"
      path = scope == "=responses" ? status.to_s : "responses.#{status}"
      object = {"description" => text(scope, path, any(description)).not_nil!} of String => JSON::Any
      if status >= 400
        unless response.templates.empty?
          @report.fail(where, "error response #{status} names a template; error bodies come from error_response, write response #{status}, desc: \"...\"")
          return object
        end
        if error = @settings.error_response
          template = @templates[error]? || raise Error.new("#{@settings.source}: error_response template #{error} not found")
          if declaration = template.declaration
            object["content"] = any({"application/json" => {"schema" => ref(template_component(template)), "example" => template_example(template, declaration.items)}})
          else
            @report.list(UNDOCUMENTED, "#{template.file} (error_response)")
          end
        elsif status == 422
          object["content"] = any({"application/json" => {"schema" => ref(validation_errors)}})
        end
        return object
      end
      if response.options["redirect"]?.try(&.as_bool?)
        object["headers"] = any({"Location" => {"schema" => {"type" => "string"}}})
      elsif type = response.options["file"]?
        object["content"] = any({type.as_s => {} of String => JSON::Any})
      elsif type = response.options["stream"]?
        object["content"] = any({type.as_s => {"schema" => {"type" => "string"}}})
      elsif !response.templates.empty?
        examples = [] of JSON::Any
        schemas = response.templates.compact_map do |written|
          key = written.includes?('/') ? written : template_key(name, written)
          template = @templates[key]?
          unless template
            @report.fail(where, "response #{status} names template #{written}, but #{key}.jbuilder does not exist")
            next
          end
          if declaration = template.declaration
            examples << template_example(template, declaration.items)
            ref(template_component(template))
          else
            @report.list(UNDOCUMENTED, "#{template.file} (#{name} response #{status})")
            nil
          end
        end
        unless schemas.empty?
          schema = schemas.size == 1 ? schemas.first : {"oneOf" => any(schemas)} of String => JSON::Any
          object["content"] = any({"application/json" => {"schema" => schema, "example" => examples.first}})
        end
      end
      object
    end

    # Templates are named like `render` does: a bare name sits beside the action.
    private def template_key(action : String, name : String) : String
      parts = action.split("::").map(&.underscore)
      name = name.sub(/\.jbuilder\z/, "")
      name.includes?('/') || parts.size < 2 ? name : (parts[0...-1] + [name]).join("/")
    end

    private def template_component(template : Jbuilder::OpenAPI::Template) : String
      declaration = template.declaration.not_nil!
      key = "template:#{template.path}"
      return key if @components.has_key?(key) || @component_names.has_key?(key)
      @component_names[key] = @config.documents.any? { |document| document.error_response == template.path } ? error_names(template.path) : template_names(template.path)
      @components[key] = JSON::Any.new({} of String => JSON::Any)
      @components[key] = JSON::Any.new(template_object(template, declaration.items, ""))
      key
    end

    private def template_object(template : Jbuilder::OpenAPI::Template, items : Array(Jbuilder::OpenAPI::Item), prefix : String) : Schema
      parts = [] of JSON::Any
      properties = {} of String => JSON::Any
      required = [] of JSON::Any
      items.each do |item|
        case item
        when Jbuilder::OpenAPI::Partial
          partial = @templates[item.path]?
          if partial && partial.declaration
            parts << JSON::Any.new(ref(template_component(partial)))
          end
        when Jbuilder::OpenAPI::Field
          properties[item.name] = JSON::Any.new(template_field(template, item, prefix.empty? ? item.name : "#{prefix}.#{item.name}"))
          required << any(item.name) unless item.options["optional"]?.try(&.as_bool?)
        end
      end
      unless properties.empty?
        object = {"type" => any("object"), "properties" => JSON::Any.new(properties)} of String => JSON::Any
        object["required"] = JSON::Any.new(required) unless required.empty?
        parts << JSON::Any.new(object)
      end
      return {"type" => any("object")} of String => JSON::Any if parts.empty?
      parts.size == 1 ? parts.first.as_h.dup : {"allOf" => JSON::Any.new(parts)} of String => JSON::Any
    end

    private def template_field(template : Jbuilder::OpenAPI::Template, field : Jbuilder::OpenAPI::Field, path : String) : Schema
      scope = "template:#{template.path}"
      description = text(scope, path, field.options["desc"]? || common_description(field.name))
      schema = template_type_schema(template, field, path)
      if values = field.options["enum"]?.try(&.as_h?)
        schema["enum"] = any(values.keys)
        meanings = translated_meanings(scope, path, values)
        schema["x-apifox-enum"] = apifox_enum(values.keys.map { |value| any(value) }, meanings) if @config.apifox?
      end
      schema = nullable(schema) if field.options["nullable"]?.try(&.as_bool?)
      schema["description"] = description if description
      schema["example"] = translated_example(scope, path, field.options["eg"]) if field.options["eg"]?
      extensions(schema, field.options)
      schema
    end

    # The type part of a template field's schema; problems are reported by `check_template`.
    private def template_type_schema(template : Jbuilder::OpenAPI::Template, field : Jbuilder::OpenAPI::Field, path : String) : Schema
      case type = field.type
      when nil
        {} of String => JSON::Any
      when "Object"
        field.items.empty? ? {"type" => any("object")} of String => JSON::Any : template_object(template, field.items, path)
      when "Array"
        items = field.items.empty? ? {} of String => JSON::Any : template_object(template, field.items, path)
        {"type" => any("array"), "items" => JSON::Any.new(items)} of String => JSON::Any
      else
        if item = type.match(/\AArray\((.+)\)\z/).try(&.[1])
          {"type" => any("array"), "items" => JSON::Any.new(scalar(item))} of String => JSON::Any
        else
          scalar(type)
        end
      end
    end

    private def scalar(type : String) : Schema
      definition = SCALARS[type]? || return {} of String => JSON::Any
      definition.transform_values { |value| any(value) }
    end

    private def template_example(template : Jbuilder::OpenAPI::Template, items : Array(Jbuilder::OpenAPI::Item), prefix = "", depth = 0) : JSON::Any
      example = {} of String => JSON::Any
      return JSON::Any.new(example) if depth > 8
      items.each do |item|
        case item
        when Jbuilder::OpenAPI::Partial
          if (partial = @templates[item.path]?) && (declaration = partial.declaration)
            template_example(partial, declaration.items, "", depth + 1).as_h?.try { |fields| example.merge!(fields) }
          end
        when Jbuilder::OpenAPI::Field
          example[item.name] = template_field_example(template, item, prefix.empty? ? item.name : "#{prefix}.#{item.name}", depth)
        end
      end
      JSON::Any.new(example)
    end

    private def template_field_example(template : Jbuilder::OpenAPI::Template, field : Jbuilder::OpenAPI::Field, path : String, depth : Int32) : JSON::Any
      if example = field.options["eg"]?
        return translated_example("template:#{template.path}", path, example)
      end
      if (values = field.options["enum"]?.try(&.as_h?)) && !values.empty?
        return any(values.keys.first)
      end
      case type = field.type
      when "Object"
        template_example(template, field.items, path, depth + 1)
      when "Array"
        any([template_example(template, field.items, path, depth + 1)])
      when nil, "JSON::Any"
        JSON::Any.new(nil)
      else
        if item = type.match(/\AArray\((.+)\)\z/).try(&.[1])
          SCALARS[item]?.try { |definition| any([placeholder(definition)]) } || any([] of String)
        else
          SCALARS[type]?.try { |definition| placeholder(definition) } || JSON::Any.new(nil)
        end
      end
    end

    # Checks a template's `openapi` block against its rendering code, once.
    private def check_template(template : Jbuilder::OpenAPI::Template) : Nil
      return unless @checked.add?("template:#{template.path}")
      if template.keys.includes?("openapi!")
        @report.fail(template.file, "json.openapi! is not a declaration; write a top-level openapi do ... end block at the end of the template")
      end
      declaration = template.declaration || return
      declared = Set(String).new
      check_items(template, declaration.items, declared)
      undeclared = template.keys.reject { |key| declared.includes?(key) }
      @undeclared[template.path] = undeclared unless undeclared.empty?
    end

    private def check_items(template : Jbuilder::OpenAPI::Template, items : Array(Jbuilder::OpenAPI::Item), declared : Set(String)) : Nil
      items.each do |item|
        case item
        when Jbuilder::OpenAPI::Partial
          unless @templates.has_key?(item.path)
            @report.fail("#{template.file}:#{item.line}", "partial #{item.path} does not exist; #{suggest(item.path, @templates.keys.select(&.includes?("partials/")))}")
          end
        when Jbuilder::OpenAPI::Field
          declared << item.name
          check_field(template, item)
          check_items(template, item.items, declared)
        end
      end
    end

    private def check_field(template : Jbuilder::OpenAPI::Template, field : Jbuilder::OpenAPI::Field) : Nil
      where = "#{template.file}:#{field.line}"
      unless template.keys.includes?(field.name)
        @report.fail(where, "field :#{field.name} is declared, but the template never writes json.#{field.name}; #{suggest(field.name, template.keys)}")
      end
      field.options.each do |option, value|
        if option == "partial"
          @report.fail(where, "partials go in a block: field :#{field.name}, Object do partial #{value.to_json} end")
        elsif hint = OPTION_HINTS[option]?
          @report.fail(where, "unknown field option #{option}; write #{hint}: instead")
        elsif !TEMPLATE_FIELD_OPTIONS.includes?(option)
          @report.fail(where, "unknown field option #{option}; use #{TEMPLATE_FIELD_OPTIONS.join(", ")}")
        end
      end
      if ext = field.options["ext"]?
        unless ext.as_h?.try(&.keys.all?(&.starts_with?("x-")))
          @report.fail(where, "ext: takes a literal hash whose keys start with x-, such as ext: {\"x-apifox-mock\" => \"@name\"}")
        end
      end
      if (values = field.options["enum"]?) && !values.as_h?
        @report.fail(where, "enum: takes a literal hash of values and their meanings, such as enum: {draft: \"Draft\"}")
      end
      type = field.type
      if type.nil?
        @report.fail(where, "template fields need a type, such as field :#{field.name}, String")
        return
      end
      container = type == "Object" || type == "Array"
      if !container && !field.items.empty?
        @report.fail(where, "only Object and Array fields take a block")
      elsif type == "Array" && field.items.empty?
        @report.fail(where, "Array fields need a block describing their items, or a scalar type such as Array(String)")
      elsif !container
        scalar_type = type.match(/\AArray\((.+)\)\z/).try(&.[1]) || type
        unless SCALARS.has_key?(scalar_type) || scalar_type == "JSON::Any"
          @report.fail(where, "unsupported type #{type}; use #{SCALARS.keys.join(", ")}, JSON::Any, Array, Object or Array(scalar)")
          return
        end
      end
      if text = field.options["desc"]?.try(&.as_s?)
        record_description(field.name, text, where)
      elsif !COMMON_FIELDS.has_key?(field.name)
        @report.list(MISSING_DESCRIPTION, "#{where}: #{field.name}")
      end
      if example = field.options["eg"]?
        schema = template_type_schema(template, field, field.name)
        if values = field.options["enum"]?.try(&.as_h?)
          schema["enum"] = any(values.keys)
        end
        schema = nullable(schema) if field.options["nullable"]?.try(&.as_bool?)
        SchemaCheck.errors(JSON::Any.new(schema), example).each do |error|
          @report.fail(where, "eg: #{example.to_json} does not fit #{field.name}: #{error.sub(/\Avalue /, "")}")
        end
      elsif !container
        @report.list(MISSING_EXAMPLE, "#{where}: #{field.name}")
      end
    end

    private def record_description(name : String, text : String, where : String) : Nil
      ((@descriptions[name] ||= {} of String => Array(String))[text] ||= [] of String) << where
    end

    private def suggest(name : String, candidates : Enumerable(String)) : String
      list = candidates.to_a.uniq
      return "nothing is available" if list.empty?
      closest = Levenshtein.find(name, list, [name.size // 3, 2].max)
      (closest ? "did you mean #{closest}? " : "") + "available: #{list.first(20).join(", ")}"
    end

    private def validation_errors : String
      key = "builtin:ValidationErrors"
      return key if @components.has_key?(key)
      @component_names[key] = {"ValidationErrors", "ValidationErrors", "ValidationErrors"}
      describe = ->(path : String, source : String) { text(key, path, any(source)).not_nil! }
      issue = {
        "type"       => any("object"),
        "required"   => any(["source", "path", "code", "params"]),
        "properties" => any({
          "source" => {"type" => any("string"), "description" => describe.call("errors.source", "Where the value came from")},
          "path"   => {"type" => any("array"), "description" => describe.call("errors.path", "Field path of names and array indexes"), "items" => any({"type" => ["string", "integer"]})},
          "code"   => {"type" => any("string"), "description" => describe.call("errors.code", "Error code: #{VALIDATION_CODES.join(", ")}. Custom rules may return other codes.")},
          "params" => {"type" => any("object"), "description" => describe.call("errors.params", "Error parameters")},
        }),
      }
      @components[key] = any({
        "type"        => any("object"),
        "description" => describe.call("", "Request validation errors"),
        "required"    => ["errors"],
        "properties"  => any({"errors" => {"type" => any("array"), "items" => any(issue)}}),
      })
      key
    end

    private def component(key : String, schema : Schema) : String
      unless @components.has_key?(key)
        @components[key] = JSON::Any.new(schema)
        @component_names[key] = contract_names(key.lchop("contract:"))
      end
      key
    end

    private def contract_key(contract : RequestValidation::Contract.class) : String
      "contract:#{contract.name}"
    end

    # Short, area-qualified and full names for each component; see `rename`.
    private def template_names(path : String) : Tuple(String, String, String)
      segments = path.split('/')
      base = camelize(segments.last)
      base += "Response" unless segments.includes?("partials")
      area = segments.size > 1 ? "#{camelize(segments.first)}.#{base}" : base
      {base, area, segments[0...-1].map { |segment| camelize(segment) }.push(base).join(".")}
    end

    # The error template of each document is `Error`; documents with different error
    # templates are only combined when checking, where the names take their area.
    private def error_names(path : String) : Tuple(String, String, String)
      segments = path.split('/')
      {"Error", segments.size > 1 ? "#{camelize(segments.first)}.Error" : "Error",
       segments[0...-1].map { |segment| camelize(segment) }.push("Error").join(".")}
    end

    private def contract_names(name : String) : Tuple(String, String, String)
      segments = name.split("::").map(&.chomp("Contract"))
      base = segments.last
      area = segments.size > 1 ? "#{segments.first}.#{base}" : base
      {base, area, segments.join(".")}
    end

    private def rename(document : JSON::Any) : JSON::Any
      groups = @component_names.keys.group_by { |key| @component_names[key][0] }
      @component_names.each do |key, (base, area, full)|
        @names[key] = if groups[base].size == 1
                        base
                      elsif @component_names.count { |_, candidate| candidate[1] == area } == 1
                        area
                      else
                        full
                      end
      end
      schemas = document["components"]?.try(&.["schemas"]?.try(&.as_h))
      if schemas
        renamed = schemas.to_a.sort_by { |key, _| @names[key] }.to_h { |key, value| {@names[key], value} }
        document["components"].as_h["schemas"] = JSON::Any.new(renamed)
      end
      replace(document, @names)
    end

    private def replace(value : JSON::Any, names : Hash(String, String)) : JSON::Any
      if hash = value.as_h?
        JSON::Any.new(hash.to_h do |key, item|
          if key == "$ref" && (target = item.as_s?) && target.starts_with?(REF_PREFIX + PLACEHOLDER)
            {key, any(REF_PREFIX + names[target.lchop(REF_PREFIX + PLACEHOLDER)])}
          else
            {key, replace(item, names)}
          end
        end)
      elsif array = value.as_a?
        JSON::Any.new(array.map { |item| replace(item, names) })
      else
        value
      end
    end

    # Adds `x-apifox-orders` to object schemas that do not set it, in declaration order.
    private def apifox_orders(value : JSON::Any, key : String? = nil) : JSON::Any
      return value if key == "example" || key == "examples"
      if hash = value.as_h?
        result = hash.to_h { |name, item| {name, apifox_orders(item, name)} }
        if (properties = hash["properties"]?.try(&.as_h?)) && !result.has_key?("x-apifox-orders")
          result["x-apifox-orders"] = any(properties.keys)
        end
        JSON::Any.new(result)
      elsif array = value.as_a?
        JSON::Any.new(array.map { |item| apifox_orders(item) })
      else
        value
      end
    end

    private def ref(key : String) : Schema
      {"$ref" => any(REF_PREFIX + PLACEHOLDER + key)} of String => JSON::Any
    end

    private def nullable(schema : Schema) : Schema
      if type = schema["type"]?
        schema["type"] = type.as_a? ? type : any([type.as_s, "null"])
        schema
      elsif schema.empty?
        schema
      else
        {"oneOf" => any([schema, {"type" => "null"}])} of String => JSON::Any
      end
    end

    private def extensions(schema : Schema, options : Options?) : Nil
      options.try(&.["ext"]?).try(&.as_h?).try &.each { |key, value| schema[key] = value }
    end

    private def common_description(name : String) : JSON::Any?
      COMMON_FIELDS[name]?.try { |description| any(description) }
    end

    private def security(schemes : Array(String)) : JSON::Any
      schemes.each do |scheme|
        unless @config.security_schemes.try(&.as_h?).try(&.has_key?(scheme))
          raise Error.new("security uses #{scheme}, which is not in security_schemes of #{Config::PATH}")
        end
      end
      any(schemes.map { |scheme| {scheme => [] of String} })
    end

    private def operation_id(id : String) : String
      count = (@operation_ids[id] += 1)
      count == 1 ? id : "#{id}_#{count}"
    end

    private def default_operation_id(segments : Array(String)) : String
      last = camelize(segments.last.underscore)
      (segments[0...-1].map(&.underscore) + [last[0].downcase + last[1..]]).join(".")
    end

    private def humanize(name : String) : String
      name.underscore.split('_').join(' ').capitalize
    end

    private def camelize(name : String) : String
      name.split('_').map(&.capitalize).join
    end

    private def relative(file : String) : String
      file.starts_with?("#{@root}/") ? file.lchop("#{@root}/") : file
    end

    private def any(value) : JSON::Any
      Runcobo::OpenAPI.any(value)
    end
  end
end
