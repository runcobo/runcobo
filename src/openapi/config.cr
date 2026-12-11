require "yaml"
require "json"

module Runcobo::OpenAPI
  class Error < Exception
  end

  # The swagger-ui-dist release /docs loads and `cobo openapi --vendor-ui` saves.
  SWAGGER_UI_VERSION = "5.36.0"

  # One document of the project: the main one, or one listed under `documents`.
  struct DocumentConfig
    # Nil for the main document.
    getter name : String?
    getter prefix : String?
    getter output : String
    getter title : String?

    def initialize(@name : String?, @prefix : String?, @output : String, @title : String?)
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
    getter info : JSON::Any
    getter servers : JSON::Any?
    getter security_schemes : JSON::Any?
    getter security : Array(String)
    getter error_response : String?
    getter default_responses : Array(Tuple(Int32, String?, Bool))
    getter headers : Array(Hash(String, JSON::Any))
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
      @info = hash["info"]? || raise Error.new("#{PATH}: info with title and version is required")
      unless @info["title"]?.try(&.as_s?) && @info["version"]?
        raise Error.new("#{PATH}: info needs title and version")
      end
      @info = JSON::Any.new(@info.as_h.transform_values { |value| value.as_s? ? value : JSON::Any.new(value.to_s) })
      @servers = hash["servers"]?
      @security_schemes = hash["security_schemes"]?
      @security = hash["security"]?.try(&.as_a?).try(&.map(&.to_s)) || [] of String
      schemes = @security_schemes.try(&.as_h?.try(&.keys)) || [] of String
      @security.each do |scheme|
        raise Error.new("#{PATH}: security uses #{scheme}, which is not in security_schemes") unless schemes.includes?(scheme)
      end
      @error_response = hash["error_response"]?.try(&.as_s?)
      @default_responses = (hash["default_responses"]?.try(&.as_h?) || {} of String => JSON::Any).map do |status, value|
        code = status.to_i? || raise Error.new("#{PATH}: default_responses keys must be status codes")
        condition = value["when"]?.try(&.as_s?)
        if condition && condition != "authenticated"
          raise Error.new("#{PATH}: default_responses #{status} when: must be authenticated")
        end
        {code, value["desc"]?.try(&.as_s?), condition == "authenticated"}
      end
      @headers = (hash["headers"]?.try(&.as_a?) || [] of JSON::Any).map do |header|
        fields = header.as_h? || raise Error.new("#{PATH}: headers items need name, required, desc and eg")
        fields.each_key do |key|
          raise Error.new("#{PATH}: unknown header key #{key}; use name, required, desc or eg") unless %w(name required desc eg).includes?(key)
        end
        raise Error.new("#{PATH}: headers items need a name") unless fields["name"]?.try(&.as_s?)
        fields
      end
      @tags = hash["tags"]?
      @strict = hash["strict"]?.try(&.as_bool?) || false
      @allow_variants = hash["allow_variants"]?.try(&.as_a?).try(&.map(&.to_s)) || [] of String
      @apifox = hash["apifox"]?.try(&.as_bool?) != false
      @documents = [DocumentConfig.new(nil, nil, output, nil)]
      (hash["documents"]?.try(&.as_h?) || {} of String => JSON::Any).each do |name, value|
        fields = value.as_h? || raise Error.new("#{PATH}: documents.#{name} needs prefix, output or title")
        fields.each_key do |key|
          unless %w(prefix output title).includes?(key)
            raise Error.new("#{PATH}: unknown key documents.#{name}.#{key}; use prefix, output or title")
          end
        end
        prefix = fields["prefix"]?.try(&.as_s?)
        raise Error.new("#{PATH}: documents.#{name}.prefix must start with /") if prefix && !prefix.starts_with?('/')
        document_output = fields["output"]?.try(&.as_s?) || "#{output.rchop(File.extname(output))}.#{name}#{File.extname(output)}"
        check_extension("documents.#{name}.output", document_output)
        @documents << DocumentConfig.new(name, prefix, document_output, fields["title"]?.try(&.as_s?))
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

    private def check_extension(key : String, path : String) : Nil
      extensions = @format == "json" ? [".json"] : [".yaml", ".yml"]
      unless extensions.includes?(File.extname(path))
        raise Error.new("#{PATH}: #{key} #{path} must end with #{extensions.join(" or ")} for format #{@format}")
      end
    end
  end
end
