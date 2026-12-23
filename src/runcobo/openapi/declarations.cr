require "json"

module Runcobo::OpenAPI
  # Converts literal values written in `openapi` blocks to JSON values. Only the
  # documentation generator calls these.
  def self.any(value : JSON::Any) : JSON::Any
    value
  end

  def self.any(value : String | Bool | Nil) : JSON::Any
    JSON::Any.new(value)
  end

  def self.any(value : Symbol) : JSON::Any
    JSON::Any.new(value.to_s)
  end

  def self.any(value : Int) : JSON::Any
    JSON::Any.new(value.to_i64)
  end

  def self.any(value : Float) : JSON::Any
    JSON::Any.new(value.to_f64)
  end

  def self.any(value : Array | Tuple) : JSON::Any
    JSON::Any.new(value.map { |item| any(item).as(JSON::Any) }.to_a)
  end

  def self.any(value : Hash | NamedTuple) : JSON::Any
    hash = {} of String => JSON::Any
    value.each { |key, item| hash[key.to_s] = any(item) }
    JSON::Any.new(hash)
  end

  alias Options = Hash(String, JSON::Any)

  # `field` in a contract's `openapi` block: documentation for one schema field.
  struct ContractField
    getter name : String
    getter options : Options
    getter line : Int32

    def initialize(@name : String, @options : Options, @line : Int32)
    end
  end

  # `response` in an action's `openapi` block.
  struct Response
    getter status : Int32
    # Template names as written (`:show_post`, `"posts/show_post"`); several mean oneOf.
    getter templates : Array(String)
    getter options : Options
    getter line : Int32

    def initialize(@status : Int32, @templates : Array(String), @options : Options, @line : Int32)
    end
  end

  # `file` in an action's `openapi` block.
  struct FileField
    getter name : String
    getter? array : Bool
    getter options : Options
    getter line : Int32

    def initialize(@name : String, @array : Bool, @options : Options, @line : Int32)
    end
  end

  # `header` in an action's `openapi` block.
  struct Header
    getter name : String
    getter options : Options
    getter line : Int32

    def initialize(@name : String, @options : Options, @line : Int32)
    end
  end

  # Everything an action's `openapi` block declares. Unset values come from conventions.
  class ActionDeclaration
    property summary : String? = nil
    property desc : String? = nil
    property operation_id : String? = nil
    property? deprecated = false
    property? hidden = false
    # True when the block writes `request`; `request_contract` is then the contract or nil.
    property? request_declared = false
    property request_contract : RequestValidation::Contract.class | Nil = nil
    # Nil when the block does not write `security`; empty for `security nil`.
    property security : Array(String)? = nil
    property consumes : Array(String)? = nil
    property ext : Options = Options.new
    getter responses = [] of Response
    getter files = [] of FileField
    getter headers = [] of Header
    property line : Int32? = nil
    property file : String? = nil
    # The document named with `document :admin`; nil follows the configured prefixes.
    property document : String? = nil
  end

  # Option names borrowed from other tools, and the name each one has here.
  OPTION_HINTS = {"description" => "desc", "example" => "eg", "examples" => "eg", "extensions" => "ext", "values" => "enum"}
end

module Runcobo
  abstract class Action
    # The documentation an action declares with `openapi do ... end`; empty by default.
    # Only the documentation generator calls it.
    def self.openapi_declaration : Runcobo::OpenAPI::ActionDeclaration
      Runcobo::OpenAPI::ActionDeclaration.new
    end

    # The file of the action's `call`, where `upload` and `validate` are read. Only the
    # documentation generator calls it.
    def self.openapi_source_file : String?
      nil
    end

    # The lines of that file that belong to the action when it shares the file with others;
    # nil for the whole file.
    def self.openapi_source_lines : Range(Int32, Int32)?
      nil
    end

    # The contract given by convention: `Posts::CreatePost` uses `Posts::CreatePostContract`.
    def self.openapi_convention_contract : RequestValidation::Contract.class | Nil
      {% begin %}
        {% contract = parse_type("::#{@type.name}Contract").resolve? %}
        {% if contract && contract < ::RequestValidation::Contract %}
          {{contract}}
        {% else %}
          nil
        {% end %}
      {% end %}
    end

    # Documents the action, written after `call`. The block only describes the interface
    # and is never run while serving requests:
    #
    # ```
    # openapi do
    #   summary "Create a post"
    #   file :cover, optional: true, desc: "Cover image", content_types: ["image/png"]
    #   response 201, :create_post
    #   response 409, desc: "Duplicate title"
    # end
    # ```
    macro openapi(&block)
      {% statements = block.body.is_a?(Nop) ? [] of ASTNode : (block.body.is_a?(Expressions) ? block.body.expressions : [block.body]) %}
      def self.openapi_declaration : Runcobo::OpenAPI::ActionDeclaration
        %declaration = Runcobo::OpenAPI::ActionDeclaration.new
        %declaration.line = {{block.line_number}}
        %declaration.file = {{block.filename}}
        {% for statement in statements %}
          {% unless statement.is_a?(Call) && statement.receiver.nil? %}
            {% statement.raise "openapi blocks contain declarations such as summary, response and file" %}
          {% end %}
          {% name = statement.name.stringify %}
          {% args = statement.args %}
          {% options = statement.named_args || [] of NamedArgument %}
          {% if statement.block %}
            {% statement.raise "#{name.id} does not take a block" %}
          {% end %}
          {% if ["summary", "desc", "operation_id"].includes?(name) %}
            {% unless args.size == 1 && args[0].is_a?(StringLiteral) && options.empty? %}
              {% statement.raise "#{name.id} takes one string literal" %}
            {% end %}
            %declaration.{{name.id}} = {{args[0]}}
          {% elsif ["deprecated", "hidden"].includes?(name) %}
            {% unless args.empty? && options.empty? %}
              {% statement.raise "#{name.id} takes no arguments" %}
            {% end %}
            %declaration.{{name.id}} = true
          {% elsif name == "request" %}
            {% unless args.size == 1 && options.empty? && (args[0].is_a?(NilLiteral) || args[0].is_a?(Path)) %}
              {% statement.raise "request takes a contract class, or nil for an action without input" %}
            {% end %}
            %declaration.request_declared = true
            %declaration.request_contract = {{args[0]}}
          {% elsif name == "security" %}
            {% unless options.empty? && (args.size == 1 && args[0].is_a?(NilLiteral) || args.size > 0 && args.all?(&.is_a?(SymbolLiteral))) %}
              {% statement.raise "security takes scheme symbols, such as security :bearer, or nil for a public action" %}
            {% end %}
            %declaration.security = [{% for arg in args %}{% unless arg.is_a?(NilLiteral) %} {{arg.id.stringify}}, {% end %}{% end %}] of String
          {% elsif name == "consumes" %}
            {% unless options.empty? && args.size > 0 && args.all?(&.is_a?(StringLiteral)) %}
              {% statement.raise "consumes takes content type strings" %}
            {% end %}
            %declaration.consumes = [{{args.splat}}] of String
          {% elsif name == "ext" %}
            {% unless args.size == 1 && args[0].is_a?(HashLiteral) && options.empty? %}
              {% statement.raise %(ext takes a literal hash, such as ext({"x-status" => "beta"})) %}
            {% end %}
            {% for key in args[0].keys %}
              {% unless key.is_a?(StringLiteral) && key.starts_with?("x-") %}
                {% key.raise "Extension keys must start with x-, such as \"x-apifox-status\"" %}
              {% end %}
            {% end %}
            %declaration.ext = Runcobo::OpenAPI.any({{args[0]}}).as_h
          {% elsif name == "response" %}
            {% unless (args.size == 1 || args.size == 2) && args[0].is_a?(NumberLiteral) %}
              {% statement.raise "response takes a status code and an optional template: response 200, :show_post" %}
            {% end %}
            {% templates = args.size == 2 ? (args[1].is_a?(ArrayLiteral) ? args[1] : [args[1]]) : [] of ASTNode %}
            {% for template in templates %}
              {% unless template.is_a?(SymbolLiteral) || template.is_a?(StringLiteral) %}
                {% template.raise "Responses name jbuilder templates, such as response 200, :show_post. Error responses only take a status and desc:, such as response 404, desc: \"Not found\"; their body comes from error_response" %}
              {% end %}
            {% end %}
            {% for option in options %}
              {% unless ["desc", "redirect", "file", "stream"].includes?(option.name.stringify) %}
                {% hint = Runcobo::OpenAPI::OPTION_HINTS[option.name.stringify] %}{% option.raise(hint ? "Unknown response option #{option.name}; write #{hint.id}: instead" : "Unknown response option #{option.name}; use desc:, redirect:, file: or stream:") %}
              {% end %}
            {% end %}
            %declaration.responses << Runcobo::OpenAPI::Response.new(
              {{args[0]}},
              [{% for template in templates %} {{template.id.stringify}}, {% end %}] of String,
              {% if options.empty? %} Runcobo::OpenAPI::Options.new, {% else %} Runcobo::OpenAPI.any({ {{options.map { |option| "#{option.name.stringify} => #{option.value}".id }.splat}} }).as_h, {% end %}
              {{statement.line_number}})
          {% elsif name == "file" %}
            {% unless args[0].is_a?(SymbolLiteral) && (args.size == 1 || args.size == 2 && args[1].stringify == "Array") %}
              {% statement.raise "file takes a name and optionally Array: file :photos, Array" %}
            {% end %}
            {% for option in options %}
              {% if option.name.stringify == "ext" %}
                {% unless option.value.is_a?(HashLiteral) && option.value.keys.all? { |key| key.is_a?(StringLiteral) && key.starts_with?("x-") } %}
                  {% option.raise "ext: takes a literal hash whose keys start with x-, such as ext: {\"x-apifox-mock\" => \"@name\"}" %}
                {% end %}
              {% end %}
              {% unless ["optional", "desc", "eg", "ext", "content_types"].includes?(option.name.stringify) %}
                {% hint = Runcobo::OpenAPI::OPTION_HINTS[option.name.stringify] %}{% option.raise(hint ? "Unknown file option #{option.name}; write #{hint.id}: instead" : "Unknown file option #{option.name}; use optional:, desc:, eg:, ext: or content_types:") %}
              {% end %}
            {% end %}
            %declaration.files << Runcobo::OpenAPI::FileField.new(
              {{args[0].id.stringify}}, {{args.size == 2}},
              {% if options.empty? %} Runcobo::OpenAPI::Options.new, {% else %} Runcobo::OpenAPI.any({ {{options.map { |option| "#{option.name.stringify} => #{option.value}".id }.splat}} }).as_h, {% end %}
              {{statement.line_number}})
          {% elsif name == "header" %}
            {% unless args.size == 1 && args[0].is_a?(StringLiteral) %}
              {% statement.raise %(header takes a header name: header "X-Device-Id", required: true) %}
            {% end %}
            {% for option in options %}
              {% if option.name.stringify == "ext" %}
                {% unless option.value.is_a?(HashLiteral) && option.value.keys.all? { |key| key.is_a?(StringLiteral) && key.starts_with?("x-") } %}
                  {% option.raise "ext: takes a literal hash whose keys start with x-, such as ext: {\"x-apifox-mock\" => \"@name\"}" %}
                {% end %}
              {% end %}
              {% unless ["required", "desc", "eg", "ext"].includes?(option.name.stringify) %}
                {% hint = Runcobo::OpenAPI::OPTION_HINTS[option.name.stringify] %}{% option.raise(hint ? "Unknown header option #{option.name}; write #{hint.id}: instead" : "Unknown header option #{option.name}; use required:, desc:, eg: or ext:") %}
              {% end %}
            {% end %}
            %declaration.headers << Runcobo::OpenAPI::Header.new(
              {{args[0]}},
              {% if options.empty? %} Runcobo::OpenAPI::Options.new, {% else %} Runcobo::OpenAPI.any({ {{options.map { |option| "#{option.name.stringify} => #{option.value}".id }.splat}} }).as_h, {% end %}
              {{statement.line_number}})
          {% elsif name == "document" %}
            {% unless args.size == 1 && args[0].is_a?(SymbolLiteral) && options.empty? %}
              {% statement.raise "document takes the name of a document in openapi.yml: document :admin" %}
            {% end %}
            %declaration.document = {{args[0].id.stringify}}
          {% elsif ["field", "required", "optional"].includes?(name) %}
            {% statement.raise "#{name.id} belongs in the contract's openapi block (request fields) or the template's openapi block (response fields); actions declare summary, request, response, file and header" %}
          {% else %}
            {% statement.raise "Unknown openapi declaration #{name.id}; use summary, desc, request, response, file, header, security, consumes, ext, operation_id, deprecated, hidden or document" %}
          {% end %}
        {% end %}
        %declaration
      end
    end

    # Documents an action written as `post "/posts", :create_post do`, below it:
    #
    # ```
    # openapi :create_post do
    #   summary "Create a post"
    #   response 201, :create_post
    # end
    # ```
    macro openapi(name, &block)
      {% class_name = name.id.stringify.camelcase %}
      {% action = @type.has_constant?(class_name) ? @type.constant(class_name) : nil %}
      {% unless action.is_a?(TypeNode) && action < @type %}
        {% name.raise "openapi #{name}: #{@type} has no action named #{name.id} above this line" %}
      {% end %}
      class {{class_name.id}}
        openapi do
          {{yield}}
        end
      end
    end
  end
end

abstract class RequestValidation::Contract
  # The documentation a contract declares with `openapi do ... end`; empty by default.
  # Only the documentation generator calls it.
  def self.openapi_fields : Array(Runcobo::OpenAPI::ContractField)
    [] of Runcobo::OpenAPI::ContractField
  end

  # The file of the contract's `openapi` block; nil without one.
  def self.openapi_file : String?
    nil
  end

  # Documents schema fields, written after `schema`. Types and constraints come from the
  # schema; this block only adds descriptions, examples, enum meanings, extensions and
  # the parameter location:
  #
  # ```
  # openapi do
  #   field :title, desc: "Title", eg: "First post"
  #   field :dry_run, in: :query, desc: "Validate without saving"
  # end
  # ```
  macro openapi(&block)
    {% statements = block.body.is_a?(Nop) ? [] of ASTNode : (block.body.is_a?(Expressions) ? block.body.expressions : [block.body]) %}
    def self.openapi_file : String?
      {{block.filename}}
    end

    def self.openapi_fields : Array(Runcobo::OpenAPI::ContractField)
      [
        {% for statement in statements %}
          {% call = statement.is_a?(Call) && statement.receiver.nil? ? statement.name.stringify : nil %}
          {% if call == "file" %}
            {% statement.raise "file belongs in the action's openapi block, next to the upload call: file :cover, desc: \"...\"" %}
          {% elsif call == "required" || call == "optional" %}
            {% statement.raise "Contract openapi blocks use field, such as field :title, desc: \"...\"; required and optional belong in schema" %}
          {% elsif call == "field" && statement.args.size == 2 %}
            {% statement.raise "Types are defined in schema; the openapi block only documents: field :#{statement.args[0].id}, desc: \"...\"" %}
          {% end %}
          {% unless call == "field" && statement.args.size == 1 && statement.args[0].is_a?(SymbolLiteral) && !statement.block %}
            {% statement.raise "Contract openapi blocks contain field :name, desc: ..., eg: ...; types belong in schema and files in the action" %}
          {% end %}
          {% options = statement.named_args || [] of NamedArgument %}
          {% for option in options %}
            {% unless ["desc", "eg", "enum", "ext", "in"].includes?(option.name.stringify) %}
              {% hint = Runcobo::OpenAPI::OPTION_HINTS[option.name.stringify] %}
              {% option.raise(hint ? "Unknown field option #{option.name}; write #{hint.id}: instead" : "Unknown field option #{option.name}; use desc:, eg:, enum:, ext: or in:") %}
            {% end %}
            {% if option.name.stringify == "enum" && !option.value.is_a?(HashLiteral) && !option.value.is_a?(NamedTupleLiteral) %}
              {% option.raise "enum: takes a literal hash of values and their meanings, such as enum: {draft: \"Draft\"}" %}
            {% end %}
            {% if option.name.stringify == "ext" %}
              {% unless option.value.is_a?(HashLiteral) && option.value.keys.all? { |key| key.is_a?(StringLiteral) && key.starts_with?("x-") } %}
                {% option.raise "ext: takes a literal hash whose keys start with x-, such as ext: {\"x-apifox-mock\" => \"@name\"}" %}
              {% end %}
            {% end %}
            {% if option.name.stringify == "in" && !["query", "body", "path"].includes?(option.value.id.stringify) %}
              {% option.raise "in: must be :query, :body or :path" %}
            {% end %}
          {% end %}
          Runcobo::OpenAPI::ContractField.new(
            {{statement.args[0].id.stringify}},
            {% if options.empty? %} Runcobo::OpenAPI::Options.new, {% else %} Runcobo::OpenAPI.any({ {{options.map { |option| "#{option.name.stringify} => #{option.value}".id }.splat}} }).as_h, {% end %}
            {{statement.line_number}}),
        {% end %}
      ] of Runcobo::OpenAPI::ContractField
    end
  end
end
