require "json"

module Runcobo::OpenAPI
  # Converts a generated OpenAPI 3.1 document to 3.0.3.
  module Version
    def self.downgrade(document : JSON::Any) : JSON::Any
      result = convert(document).as_h
      result["openapi"] = JSON::Any.new("3.0.3")
      JSON::Any.new(result)
    end

    private def self.convert(value : JSON::Any, key : String? = nil) : JSON::Any
      return value if key == "example" || key == "examples"
      if array = value.as_a?
        return JSON::Any.new(array.map { |item| convert(item) })
      end
      hash = value.as_h? || return value
      converted = hash.to_h { |name, item| {name, convert(item, name)} }
      key == "properties" ? JSON::Any.new(converted) : JSON::Any.new(schema(converted))
    end

    # 3.1 schema keywords and their 3.0 equivalents.
    private def self.schema(hash : Hash(String, JSON::Any)) : Hash(String, JSON::Any)
      if (types = hash["type"]?.try(&.as_a?))
        names = types.map(&.as_s)
        hash["nullable"] = JSON::Any.new(true) if names.includes?("null")
        names.delete("null")
        if names.size == 1
          hash["type"] = JSON::Any.new(names.first)
        else
          hash.delete("type")
          hash["oneOf"] = JSON::Any.new(names.map { |name| JSON::Any.new({"type" => JSON::Any.new(name)}) })
        end
      end
      if (choices = hash["oneOf"]?.try(&.as_a?)) && choices.any? { |choice| choice["type"]? == "null" }
        rest = choices.reject { |choice| choice["type"]? == "null" }
        hash.delete("oneOf")
        if rest.size == 1 && rest.first["$ref"]?
          hash["allOf"] = JSON::Any.new(rest)
        elsif rest.size == 1
          rest.first.as_h.each { |name, item| hash[name] ||= item }
        else
          hash["oneOf"] = JSON::Any.new(rest)
        end
        hash["nullable"] = JSON::Any.new(true)
      end
      {"exclusiveMinimum" => "minimum", "exclusiveMaximum" => "maximum"}.each do |exclusive, bound|
        if (limit = hash[exclusive]?) && !limit.raw.is_a?(Bool)
          hash[bound] = limit
          hash[exclusive] = JSON::Any.new(true)
        end
      end
      if hash.delete("contentMediaType")
        hash["format"] = JSON::Any.new("binary")
      end
      if (reference = hash["$ref"]?) && hash.size > 1
        hash.delete("$ref")
        hash["allOf"] = JSON::Any.new([JSON::Any.new({"$ref" => reference})])
      end
      hash
    end
  end
end
