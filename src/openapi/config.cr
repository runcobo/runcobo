require "yaml"

module Runcobo::OpenAPI
  class Error < Exception
  end

  # config/openapi/openapi.yml. Its presence turns OpenAPI on.
  class Config
    PATH = "config/openapi/openapi.yml"
    KEYS = %w(version output format locales strict info servers security_schemes security error_response
      default_responses headers tags allow_variants apifox documents)

    getter version : String
    getter output : String
    getter locale : String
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
    getter notes = [] of String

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
      raise Error.new("#{PATH}: version #{@version} is not supported yet; use 3.1.0") unless @version == "3.1.0"
      @output = hash["output"]?.try(&.as_s?) || "swagger/openapi.json"
      format = hash["format"]?.try(&.as_s?) || "json"
      raise Error.new("#{PATH}: format #{format} is not supported yet; use json") unless format == "json"
      raise Error.new("#{PATH}: documents are not supported yet") if hash["documents"]?
      locales = hash["locales"]?.try(&.as_a?).try(&.map(&.to_s)) || ["en"]
      @locale = locales.first? || "en"
      @notes << "Only the default locale #{@locale} is generated; translations are not supported yet." if locales.size > 1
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
    end
  end
end
