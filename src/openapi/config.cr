require "yaml"
require "json"

module Runcobo::OpenAPI
  class Error < Exception
  end

  # The swagger-ui-dist release /docs loads and `cobo openapi --vendor-ui` saves.
  SWAGGER_UI_VERSION = "5.36.0"

  # One document of the project: the main one, or one listed under `documents`, with
  # the settings it uses. A listed document starts from the global settings; its
  # `info` fields replace the global ones one by one, and its `servers`,
  # `error_response`, `default_responses` and `headers` replace them whole.
  struct DocumentConfig
    # Nil for the main document.
    getter name : String?
    getter prefix : String?
    getter output : String
    getter info : JSON::Any
    getter servers : JSON::Any?
    getter error_response : String?
    getter default_responses : Array(Tuple(Int32, String?, Bool))
    getter headers : Array(Hash(String, JSON::Any))
    # Where the settings are written, for messages: `config/openapi/openapi.yml` or
    # `documents.admin in config/openapi/openapi.yml`.
    getter source : String

    def initialize(@name : String?, @prefix : String?, @output : String, @info : JSON::Any, @servers : JSON::Any?,
                   @error_response : String?, @default_responses : Array(Tuple(Int32, String?, Bool)),
                   @headers : Array(Hash(String, JSON::Any)), @source : String)
    end

    # The file of one locale: `swagger/openapi.json` becomes `swagger/openapi.ja.json`.
    def output_for(locale : String, default : String) : String
      return @output if locale == default
      extension = File.extname(@output)
      "#{@output.rchop(extension)}.#{locale}#{extension}"
    end
  end

  # config/openapi/openapi.yml. Its presence turns OpenAPI on.
  class Config
    PATH        = "config/openapi/openapi.yml"
    LOCALES_DIR = "config/openapi/locales"
    KEYS        = %w(version output format locales strict info servers security_schemes security error_response
      default_responses headers tags allow_variants apifox documents)

    getter version : String
    getter format : String
    getter locales : Array(String)
    getter security_schemes : JSON::Any?
    getter security : Array(String)
    getter tags : JSON::Any?
    getter? strict : Bool
    getter allow_variants : Array(String)
    getter? apifox : Bool
    # The main document first, then those under `documents`.
    getter documents : Array(DocumentConfig)

    def self.enabled?(root : Path) : Bool
      File.file?(root / PATH)
    end

    def self.load(root : Path) : self
      path = root / PATH
      raise Error.new("OpenAPI is not enabled: #{PATH} does not exist. Run cobo add openapi first.") unless File.file?(path)
      new(JSON.parse(YAML.parse(File.read(path)).to_json))
    rescue error : YAML::ParseException
      raise Error.new("#{PATH}: #{error.message}")
    end

    def initialize(data : JSON::Any)
      hash = data.as_h? || raise Error.new("#{PATH} must be a mapping")
      hash.each_key do |key|
        raise Error.new("#{PATH}: unknown key #{key}; known keys: #{KEYS.join(", ")}") unless KEYS.includes?(key)
      end
      @version = hash["version"]?.try(&.to_s) || "3.1.0"
      raise Error.new("#{PATH}: version must be 3.1.0 or 3.0.3") unless %w(3.1.0 3.0.3).includes?(@version)
      @format = hash["format"]?.try(&.as_s?) || "json"
      raise Error.new("#{PATH}: format must be json or yaml") unless %w(json yaml).includes?(@format)
      extension = @format == "json" ? ".json" : ".yaml"
      output = hash["output"]?.try(&.as_s?) || "swagger/openapi#{extension}"
      check_extension("output", output)
      @locales = hash["locales"]?.try(&.as_a?).try(&.map(&.to_s)) || ["en"]
      raise Error.new("#{PATH}: locales needs at least the default locale") if @locales.empty?
      info = hash["info"]? || raise Error.new("#{PATH}: info with title and version is required")
      info = info.as_h? || raise Error.new("#{PATH}: info needs title and version")
      unless info["title"]?.try(&.as_s?) && info["version"]?
        raise Error.new("#{PATH}: info needs title and version")
      end
      @security_schemes = hash["security_schemes"]?
      @security = hash["security"]?.try(&.as_a?).try(&.map(&.to_s)) || [] of String
      schemes = @security_schemes.try(&.as_h?.try(&.keys)) || [] of String
      @security.each do |scheme|
        raise Error.new("#{PATH}: security uses #{scheme}, which is not in security_schemes") unless schemes.includes?(scheme)
      end
      main = DocumentConfig.new(nil, nil, output, strings(info), hash["servers"]?, hash["error_response"]?.try(&.as_s?),
        default_responses(hash["default_responses"]?, ""), headers(hash["headers"]?, ""), PATH)
      @tags = hash["tags"]?
      @strict = hash["strict"]?.try(&.as_bool?) || false
      @allow_variants = hash["allow_variants"]?.try(&.as_a?).try(&.map(&.to_s)) || [] of String
      @apifox = hash["apifox"]?.try(&.as_bool?) != false
      @documents = [main]
      (hash["documents"]?.try(&.as_h?) || {} of String => JSON::Any).each do |name, value|
        @documents << document(name, value, main)
      end
    end

    def locale : String
      @locales.first
    end

    # The main document's file.
    def output : String
      @documents.first.output
    end

    def document?(name : String) : DocumentConfig?
      @documents.find { |document| document.name == name }
    end

    # The main document's settings.
    def info : JSON::Any
      @documents.first.info
    end

    def error_response : String?
      @documents.first.error_response
    end

    def default_responses : Array(Tuple(Int32, String?, Bool))
      @documents.first.default_responses
    end

    def headers : Array(Hash(String, JSON::Any))
      @documents.first.headers
    end

    DOCUMENT_KEYS = %w(prefix output info servers error_response default_responses headers)

    private def document(name : String, value : JSON::Any, main : DocumentConfig) : DocumentConfig
      scope = "documents.#{name}."
      fields = value.as_h? || raise Error.new("#{PATH}: documents.#{name} needs #{DOCUMENT_KEYS.join(", ")} or some of them")
      fields.each_key do |key|
        raise Error.new("#{PATH}: unknown key #{scope}#{key}; use #{DOCUMENT_KEYS.join(", ")}") unless DOCUMENT_KEYS.includes?(key)
      end
      prefix = fields["prefix"]?.try(&.as_s?)
      raise Error.new("#{PATH}: #{scope}prefix must start with /") if prefix && !prefix.starts_with?('/')
      main_output = main.output
      output = fields["output"]?.try(&.as_s?) || "#{main_output.rchop(File.extname(main_output))}.#{name}#{File.extname(main_output)}"
      check_extension("#{scope}output", output)
      info = main.info.as_h.dup
      if overrides = fields["info"]?
        (overrides.as_h? || raise Error.new("#{PATH}: #{scope}info must be a mapping")).each { |key, item| info[key] = item }
      end
      DocumentConfig.new(name, prefix, output, strings(info),
        fields.has_key?("servers") ? fields["servers"] : main.servers,
        fields.has_key?("error_response") ? fields["error_response"].as_s? : main.error_response,
        fields.has_key?("default_responses") ? default_responses(fields["default_responses"], scope) : main.default_responses,
        fields.has_key?("headers") ? headers(fields["headers"], scope) : main.headers,
        "documents.#{name} in #{PATH}")
    end

    private def strings(info : Hash(String, JSON::Any)) : JSON::Any
      JSON::Any.new(info.transform_values { |value| value.as_s? ? value : JSON::Any.new(value.to_s) })
    end

    private def default_responses(value : JSON::Any?, scope : String) : Array(Tuple(Int32, String?, Bool))
      (value.try(&.as_h?) || {} of String => JSON::Any).map do |status, item|
        code = status.to_i? || raise Error.new("#{PATH}: #{scope}default_responses keys must be status codes")
        condition = item["when"]?.try(&.as_s?)
        if condition && condition != "authenticated"
          raise Error.new("#{PATH}: #{scope}default_responses #{status} when: must be authenticated")
        end
        {code, item["desc"]?.try(&.as_s?), condition == "authenticated"}
      end
    end

    private def headers(value : JSON::Any?, scope : String) : Array(Hash(String, JSON::Any))
      (value.try(&.as_a?) || [] of JSON::Any).map do |header|
        fields = header.as_h? || raise Error.new("#{PATH}: #{scope}headers items need name, required, desc and eg")
        fields.each_key do |key|
          raise Error.new("#{PATH}: unknown #{scope}header key #{key}; use name, required, desc or eg") unless %w(name required desc eg).includes?(key)
        end
        raise Error.new("#{PATH}: #{scope}headers items need a name") unless fields["name"]?.try(&.as_s?)
        fields
      end
    end

    private def check_extension(key : String, path : String) : Nil
      extensions = @format == "json" ? [".json"] : [".yaml", ".yml"]
      unless extensions.includes?(File.extname(path))
        raise Error.new("#{PATH}: #{key} #{path} must end with #{extensions.join(" or ")} for format #{@format}")
      end
    end
  end
end
