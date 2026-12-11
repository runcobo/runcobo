require "json"

module Runcobo::OpenAPI
  # Checks a value against the subset of JSON Schema the generator writes. Used for
  # examples when generating, and for rendered responses in tests.
  module SchemaCheck
    REF_PREFIX = "#/components/schemas/"

    def self.errors(schema : JSON::Any, value : JSON::Any, components : Hash(String, JSON::Any) = {} of String => JSON::Any,
                    path : String = "") : Array(String)
      errors = [] of String
      check(schema, value, components, path, errors)
      errors
    end

    private def self.check(schema : JSON::Any, value : JSON::Any, components : Hash(String, JSON::Any), path : String,
                           errors : Array(String)) : Nil
      hash = schema.as_h? || return
      label = path.empty? ? "value" : path
      if target = hash["$ref"]?.try(&.as_s?)
        if referenced = components[target.lchop(REF_PREFIX)]?
          check(referenced, value, components, path, errors)
        end
        return
      end
      if parts = hash["allOf"]?.try(&.as_a?)
        parts.each { |part| check(part, value, components, path, errors) }
      end
      if options = hash["oneOf"]?.try(&.as_a?)
        matches = options.count { |option| errors(option, value, components, path).empty? }
        errors << "#{label} matches none of the declared shapes" if matches == 0
      end
      if types = hash["type"]?
        allowed = types.as_a?.try(&.map(&.as_s)) || [types.as_s]
        if hash["nullable"]?.try(&.as_bool?)
          allowed << "null"
        end
        actual = type_of(value)
        unless allowed.includes?(actual) || (actual == "integer" && allowed.includes?("number"))
          errors << "#{label} should be #{allowed.join(" or ")}, got #{actual == "null" ? "null" : "#{actual} #{value.to_json}"}"
          return
        end
      end
      return if value.raw.nil?
      if values = hash["enum"]?.try(&.as_a?)
        errors << "#{label} #{value.to_json} is not one of #{values.to_json}" unless values.includes?(value)
      end
      if string = value.as_s?
        hash["minLength"]?.try(&.as_i64?).try { |min| errors << "#{label} is shorter than #{min}" if string.size < min }
        hash["maxLength"]?.try(&.as_i64?).try { |max| errors << "#{label} is longer than #{max}" if string.size > max }
        if hash["format"]?.try(&.as_s?) == "date-time"
          begin
            Time::Format::RFC_3339.parse(string)
          rescue Time::Format::Error
            errors << "#{label} #{string.inspect} is not an RFC 3339 date-time"
          end
        end
      end
      if number = number_of(value)
        hash["minimum"]?.try { |min| errors << "#{label} is less than #{min}" if number < min.as_f }
        hash["maximum"]?.try { |max| errors << "#{label} is greater than #{max}" if number > max.as_f }
        hash["exclusiveMinimum"]?.try { |min| errors << "#{label} must be greater than #{min}" if (min.as_f? || min.as_i64?.try(&.to_f)) && number <= min.as_f }
        hash["exclusiveMaximum"]?.try { |max| errors << "#{label} must be less than #{max}" if (max.as_f? || max.as_i64?.try(&.to_f)) && number >= max.as_f }
      end
      if array = value.as_a?
        hash["minItems"]?.try(&.as_i64?).try { |min| errors << "#{label} has fewer than #{min} items" if array.size < min }
        hash["maxItems"]?.try(&.as_i64?).try { |max| errors << "#{label} has more than #{max} items" if array.size > max }
        if items = hash["items"]?
          array.each_with_index { |item, index| check(items, item, components, "#{path}[#{index}]", errors) }
        end
      end
      if object = value.as_h?
        (hash["required"]?.try(&.as_a?) || [] of JSON::Any).each do |name|
          errors << "#{join(path, name.as_s)} is missing" unless object.has_key?(name.as_s)
        end
        hash["properties"]?.try(&.as_h?).try &.each do |name, property|
          if item = object[name]?
            check(property, item, components, join(path, name), errors)
          end
        end
      end
    end

    private def self.join(path : String, name : String) : String
      path.empty? ? name : "#{path}.#{name}"
    end

    private def self.number_of(value : JSON::Any) : Float64?
      value.as_i64?.try(&.to_f) || value.as_f?
    end

    private def self.type_of(value : JSON::Any) : String
      case value.raw
      when Nil     then "null"
      when Bool    then "boolean"
      when Int64   then "integer"
      when Float64 then "number"
      when String  then "string"
      when Array   then "array"
      else              "object"
      end
    end
  end
end
