require "json"
require "http/status"
require "./config"

module Runcobo::OpenAPI
  # One action as the generator sees it: its declaration and its conventional contract.
  struct ActionSource
    getter declaration : ActionDeclaration
    getter convention_contract : RequestValidation::Contract.class | Nil

    def initialize(@declaration : ActionDeclaration, @convention_contract : RequestValidation::Contract.class | Nil)
    end
  end

  # Builds an OpenAPI 3.1 document from routes, action and contract declarations,
  # contract metadata and the `openapi` blocks of jbuilder templates.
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

    getter operations = 0
    @templates : Hash(String, Jbuilder::OpenAPI::Template)

    def initialize(@root : Path, @config : Config, @actions : Hash(String, ActionSource),
                   templates : Array(Jbuilder::OpenAPI::Template), @routes : Array(Runcobo::Route),
                   @view_root : String?)
      @templates = templates.to_h { |template| {template.path, template} }
      @components = {} of String => JSON::Any
      @component_names = {} of String => Tuple(String, String, String)
      @operation_ids = Hash(String, Int32).new(0)
    end

    def self.run(root : Path, actions : Hash(String, ActionSource), templates : Array(Jbuilder::OpenAPI::Template),
                 routes : Array(Runcobo::Route), view_root : String?) : Nil
      config = Config.load(root)
      generator = new(root, config, actions, templates, routes, view_root)
      document = generator.document
      path = root / config.output
      Dir.mkdir_p(path.parent)
      File.write(path, document.to_pretty_json + "\n")
      config.notes.each { |note| STDERR.puts "note: #{note}" }
      puts "Wrote #{config.output} (#{generator.operations} operations)"
    rescue error : Error
      STDERR.puts error.message
      exit 1
    end

    def document : JSON::Any
      paths = {} of String => JSON::Any
      @routes.each do |route|
        next if route.method == "WS"
        source = @actions[route.action]? || next
        next if hidden?(route.action, source.declaration)
        path = route.url.gsub(/[:*]([A-Za-z_][A-Za-z0-9_]*)/) { "{#{$1}}" }
        item = paths[path]?.try(&.as_h) || {} of String => JSON::Any
        item[route.method.downcase] = JSON::Any.new(operation(route, source))
        paths[path] = JSON::Any.new(item)
        @operations += 1
      end
      document = {"openapi" => any("3.1.0"), "info" => @config.info} of String => JSON::Any
      @config.servers.try { |servers| document["servers"] = servers }
      document["security"] = security(@config.security) unless @config.security.empty?
      @config.tags.try { |tags| document["tags"] = tags }
      document["paths"] = JSON::Any.new(paths)
      components = {} of String => JSON::Any
      components["schemas"] = JSON::Any.new(@components) unless @components.empty?
      @config.security_schemes.try { |schemes| components["securitySchemes"] = schemes }
      document["components"] = JSON::Any.new(components) unless components.empty?
      rename(JSON::Any.new(document))
    end

    private def hidden?(name : String, declaration : ActionDeclaration) : Bool
      return true if declaration.hidden? || name == "Runcobo::Healthcheck"
      key = template_key(name, name.split("::").last.underscore)
      !@templates.has_key?(key) && !!@view_root.try { |root| File.file?(@root / root / "#{key}.water") }
    end

    private def operation(route : Runcobo::Route, source : ActionSource) : Schema
      declaration = source.declaration
      name = route.action
      contract = declaration.request_declared? ? declaration.request_contract : source.convention_contract
      operation = {} of String => JSON::Any
      segments = name.split("::")
      operation["tags"] = any([segments.first]) if segments.size > 1
      operation["summary"] = any(declaration.summary || humanize(segments.last))
      operation["description"] = any(declaration.desc.not_nil!) if declaration.desc
      operation["operationId"] = any(operation_id(declaration.operation_id || default_operation_id(segments)))
      operation["deprecated"] = any(true) if declaration.deprecated?
      operation["security"] = security(declaration.security.not_nil!) if declaration.security
      parameters, body = request(route, name, declaration, contract)
      operation["parameters"] = JSON::Any.new(parameters) unless parameters.empty?
      operation["requestBody"] = JSON::Any.new(body) if body
      authenticated = !(declaration.security || @config.security).empty?
      operation["responses"] = JSON::Any.new(responses(name, declaration, !contract.nil?, authenticated))
      declaration.ext.each { |key, value| operation[key] = value }
      operation
    end

    # Parameters by location, and the request body for body fields and files.
    private def request(route : Runcobo::Route, name : String, declaration : ActionDeclaration,
                        contract : RequestValidation::Contract.class | Nil) : {Array(JSON::Any), Schema?}
      route_params = route.url.scan(/[:*]([A-Za-z_][A-Za-z0-9_]*)/).map(&.[1])
      body_method = %w(POST PUT PATCH).includes?(route.method)
      parameters = [] of JSON::Any
      body_fields = [] of RequestValidation::FieldMetadata
      docs = {} of String => ContractField
      if contract
        docs = contract_docs(contract)
        contract.fields.each do |field|
          doc = docs[field.name]?
          location = doc.try(&.options["in"]?).try(&.as_s) ||
                     (route_params.includes?(field.name) ? "path" : (body_method ? "body" : "query"))
          if location == "path" && !route_params.includes?(field.name)
            raise Error.new("#{name}: #{field.name} is declared in: :path, but the route #{route.url} has no :#{field.name}")
          end
          if location == "body"
            body_fields << field
          else
            parameters << JSON::Any.new(parameter(field, doc, location))
          end
        end
      end
      route_params.each do |param|
        next if contract && contract.fields.any? { |field| field.name == param }
        parameters << JSON::Any.new({"name" => any(param), "in" => any("path"), "required" => any(true), "schema" => any({"type" => "string"})} of String => JSON::Any)
      end
      (@config.headers.map { |header| {header["name"].as_s, header} } +
        declaration.headers.map { |header| {header.name, header.options} }).each do |header_name, options|
        parameter = {"name" => any(header_name), "in" => any("header")} of String => JSON::Any
        parameter["required"] = any(true) if options["required"]?.try(&.as_bool?)
        parameter["description"] = options["desc"] if options["desc"]?
        parameter["example"] = options["eg"] if options["eg"]?
        parameter["schema"] = any({"type" => "string"})
        extensions(parameter, options)
        parameters << JSON::Any.new(parameter)
      end
      return {parameters, nil} if body_fields.empty? && declaration.files.empty?
      schema = object_schema(body_fields, docs)
      properties = schema["properties"]?.try(&.as_h) || {} of String => JSON::Any
      required = schema["required"]?.try(&.as_a) || [] of JSON::Any
      encoding = {} of String => JSON::Any
      declaration.files.each do |file|
        properties[file.name] = JSON::Any.new(file_schema(file))
        required << any(file.name) unless file.options["optional"]?.try(&.as_bool?)
        if types = file.options["content_types"]?
          encoding[file.name] = any({"contentType" => types.as_a.map(&.as_s).join(", ")})
        end
      end
      schema["properties"] = JSON::Any.new(properties)
      required.empty? ? schema.delete("required") : (schema["required"] = JSON::Any.new(required))
      schema_value = JSON::Any.new(contract ? ref(component(contract_key(contract), schema)) : schema)
      content = {} of String => JSON::Any
      if declaration.files.empty?
        (declaration.consumes || ["application/json"]).each { |type| content[type] = any({"schema" => schema_value}) }
      else
        if declaration.consumes
          raise Error.new("#{name}: actions with file use multipart/form-data already; remove consumes")
        end
        multipart = {"schema" => schema_value} of String => JSON::Any
        multipart["encoding"] = JSON::Any.new(encoding) unless encoding.empty?
        content["multipart/form-data"] = JSON::Any.new(multipart)
      end
      body = {"content" => JSON::Any.new(content)} of String => JSON::Any
      body["required"] = any(true) unless required.empty?
      {parameters, body}
    end

    private def parameter(field : RequestValidation::FieldMetadata, doc : ContractField?, location : String) : Schema
      parameter = {"name" => any(field.name), "in" => any(location)} of String => JSON::Any
      parameter["required"] = any(true) if location == "path" || field.required?
      description = doc.try(&.options["desc"]?) || common_description(field.name)
      parameter["description"] = description if description
      parameter["example"] = doc.not_nil!.options["eg"] if doc && doc.options["eg"]?
      parameter["schema"] = JSON::Any.new(field_type_schema(field))
      if field.array?
        parameter["style"] = any("form")
        parameter["explode"] = any(true)
      end
      extensions(parameter, doc.try(&.options))
      parameter
    end

    private def object_schema(fields : Array(RequestValidation::FieldMetadata), docs : Hash(String, ContractField), *, strict : Bool = false) : Schema
      properties = {} of String => JSON::Any
      required = [] of JSON::Any
      fields.each do |field|
        properties[field.name] = JSON::Any.new(contract_field_schema(field, docs[field.name]?))
        required << any(field.name) if field.required?
      end
      schema = {"type" => any("object"), "properties" => JSON::Any.new(properties)} of String => JSON::Any
      schema["required"] = JSON::Any.new(required) unless required.empty?
      schema["additionalProperties"] = any(false) if strict
      schema
    end

    private def contract_field_schema(field : RequestValidation::FieldMetadata, doc : ContractField?) : Schema
      schema = field_type_schema(field)
      description = doc.try(&.options["desc"]?) || common_description(field.name)
      schema["description"] = description if description
      schema["example"] = doc.not_nil!.options["eg"] if doc && doc.options["eg"]?
      extensions(schema, doc.try(&.options))
      schema
    end

    # Type and constraints of a contract field, following the request_validation metadata.
    private def field_type_schema(field : RequestValidation::FieldMetadata) : Schema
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
          schema["enum"] = any(field.allowed_values.not_nil!) if field.allowed_values
        end
        schema["minimum"] = any(field.gteq.not_nil!) if field.gteq
        schema["maximum"] = any(field.lteq.not_nil!) if field.lteq
        schema["exclusiveMinimum"] = any(field.gt.not_nil!) if field.gt
        schema["exclusiveMaximum"] = any(field.lt.not_nil!) if field.lt
      end
      field.nullable? ? nullable(schema) : schema
    end

    private def contract_component(contract : RequestValidation::Contract.class) : String
      component(contract_key(contract), object_schema(contract.fields, contract_docs(contract), strict: true))
    end

    private def contract_docs(contract : RequestValidation::Contract.class) : Hash(String, ContractField)
      contract.openapi_fields.to_h { |field| {field.name, field} }
    end

    private def file_schema(file : FileField) : Schema
      types = file.options["content_types"]?.try(&.as_a.map(&.as_s)) || [] of String
      single = {"type" => any("string"), "contentMediaType" => any(types.size == 1 ? types.first : "application/octet-stream")} of String => JSON::Any
      schema = file.array? ? {"type" => any("array"), "items" => JSON::Any.new(single)} of String => JSON::Any : single
      schema["description"] = file.options["desc"] if file.options["desc"]?
      schema["example"] = file.options["eg"] if file.options["eg"]?
      extensions(schema, file.options)
      schema
    end

    private def responses(name : String, declaration : ActionDeclaration, validates : Bool, authenticated : Bool) : Schema
      responses = {} of String => JSON::Any
      declared = declaration.responses.dup
      default = template_key(name, name.split("::").last.underscore)
      if @templates.has_key?(default) && declared.none? { |response| (200..299).includes?(response.status) }
        declared.unshift(Response.new(200, [default], Options.new, 0))
      end
      declared.each do |response|
        raise Error.new("#{name}: response #{response.status} is declared twice") if responses.has_key?(response.status.to_s)
        responses[response.status.to_s] = JSON::Any.new(response_object(name, response))
      end
      if validates && !responses.has_key?("422")
        responses["422"] = JSON::Any.new(response_object(name, Response.new(422, [] of String, Options.new, 0)))
      end
      @config.default_responses.each do |status, desc, when_authenticated|
        next if when_authenticated && !authenticated
        next if responses.has_key?(status.to_s)
        options = desc ? {"desc" => any(desc)} of String => JSON::Any : Options.new
        responses[status.to_s] = JSON::Any.new(response_object(name, Response.new(status, [] of String, options, 0)))
      end
      responses
    end

    private def response_object(name : String, response : Response) : Schema
      status = response.status
      description = response.options["desc"]?.try(&.as_s) || HTTP::Status.from_value?(status).try(&.description) || "Response"
      object = {"description" => any(description)} of String => JSON::Any
      if status >= 400
        unless response.templates.empty?
          raise Error.new("#{name}: error response #{status} names a template; error bodies come from error_response, write response #{status}, desc: \"...\"")
        end
        if error = @config.error_response
          template = @templates[error]? || raise Error.new("#{Config::PATH}: error_response template #{error} not found")
          if template.declaration
            object["content"] = any({"application/json" => {"schema" => ref(template_component(template))}})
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
        schemas = response.templates.map do |written|
          key = written.includes?('/') ? written : template_key(name, written)
          template = @templates[key]? || raise Error.new("#{name}: response #{status} names template #{written}, but #{key}.jbuilder does not exist")
          template.declaration ? ref(template_component(template)) : nil
        end.compact
        unless schemas.empty?
          schema = schemas.size == 1 ? schemas.first : {"oneOf" => any(schemas)} of String => JSON::Any
          object["content"] = any({"application/json" => {"schema" => schema}})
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
      @component_names[key] = template_names(template.path)
      @components[key] = JSON::Any.new({} of String => JSON::Any)
      @components[key] = JSON::Any.new(template_object(template, declaration.items))
      key
    end

    private def template_object(template : Jbuilder::OpenAPI::Template, items : Array(Jbuilder::OpenAPI::Item)) : Schema
      parts = [] of JSON::Any
      properties = {} of String => JSON::Any
      required = [] of JSON::Any
      items.each do |item|
        case item
        in Jbuilder::OpenAPI::Partial
          partial = @templates[item.path]? || raise Error.new("#{template.file}:#{item.line}: partial #{item.path} does not exist")
          if partial.declaration
            parts << JSON::Any.new(ref(template_component(partial)))
          end
        in Jbuilder::OpenAPI::Field
          properties[item.name] = JSON::Any.new(template_field(template, item))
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

    private def template_field(template : Jbuilder::OpenAPI::Template, field : Jbuilder::OpenAPI::Field) : Schema
      location = "#{template.file}:#{field.line}"
      field.options.each_key do |option|
        unless TEMPLATE_FIELD_OPTIONS.includes?(option)
          raise Error.new("#{location}: unknown field option #{option}; use #{TEMPLATE_FIELD_OPTIONS.join(", ")}")
        end
      end
      type = field.type || raise Error.new("#{location}: template fields need a type, such as field :#{field.name}, String")
      schema = case type
               when "Object"
                 field.items.empty? ? {"type" => any("object")} of String => JSON::Any : template_object(template, field.items)
               when "Array"
                 raise Error.new("#{location}: Array fields need a block describing their items, or a scalar type such as Array(String)") if field.items.empty?
                 {"type" => any("array"), "items" => JSON::Any.new(template_object(template, field.items))} of String => JSON::Any
               else
                 raise Error.new("#{location}: only Object and Array fields take a block") unless field.items.empty?
                 if item = type.match(/\AArray\((.+)\)\z/).try(&.[1])
                   {"type" => any("array"), "items" => JSON::Any.new(scalar(item, location))} of String => JSON::Any
                 else
                   scalar(type, location)
                 end
               end
      if values = field.options["enum"]?
        hash = values.as_h? || raise Error.new("#{location}: enum: takes a literal hash of values and their meanings")
        schema["enum"] = any(hash.keys)
      end
      schema = nullable(schema) if field.options["nullable"]?.try(&.as_bool?)
      description = field.options["desc"]? || common_description(field.name)
      schema["description"] = description if description
      schema["example"] = field.options["eg"] if field.options["eg"]?
      extensions(schema, field.options)
      schema
    end

    private def scalar(type : String, location : String) : Schema
      return {} of String => JSON::Any if type == "JSON::Any"
      definition = SCALARS[type]? || raise Error.new("#{location}: unsupported type #{type}; use #{SCALARS.keys.join(", ")}, JSON::Any, Array, Object or Array(scalar)")
      definition.transform_values { |value| any(value) }
    end

    private def validation_errors : String
      key = "builtin:ValidationErrors"
      return key if @components.has_key?(key)
      @component_names[key] = {"ValidationErrors", "ValidationErrors", "ValidationErrors"}
      issue = {
        "type"       => "object",
        "required"   => ["source", "path", "code", "params"],
        "properties" => {
          "source" => {"type" => "string", "description" => "Where the value came from"},
          "path"   => {"type" => "array", "description" => "Field path of names and array indexes", "items" => {"type" => ["string", "integer"]}},
          "code"   => {"type" => "string", "description" => "Error code", "enum" => VALIDATION_CODES},
          "params" => {"type" => "object", "description" => "Error parameters"},
        },
      }
      @components[key] = any({
        "type"        => "object",
        "description" => "Request validation errors",
        "required"    => ["errors"],
        "properties"  => {"errors" => {"type" => "array", "items" => issue}},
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

    private def contract_names(name : String) : Tuple(String, String, String)
      segments = name.split("::").map(&.chomp("Contract"))
      base = segments.last
      area = segments.size > 1 ? "#{segments.first}.#{base}" : base
      {base, area, segments.join(".")}
    end

    private def rename(document : JSON::Any) : JSON::Any
      names = {} of String => String
      groups = @component_names.keys.group_by { |key| @component_names[key][0] }
      @component_names.each do |key, (base, area, full)|
        names[key] = if groups[base].size == 1
                       base
                     elsif @component_names.count { |_, candidate| candidate[1] == area } == 1
                       area
                     else
                       full
                     end
      end
      schemas = document["components"]?.try(&.["schemas"]?.try(&.as_h))
      if schemas
        renamed = schemas.to_a.sort_by { |key, _| names[key] }.to_h { |key, value| {names[key], value} }
        document["components"].as_h["schemas"] = JSON::Any.new(renamed)
      end
      replace(document, names)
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

    private def any(value) : JSON::Any
      Runcobo::OpenAPI.any(value)
    end
  end
end
