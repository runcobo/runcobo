module Runcobo::OpenAPI
  # Findings of one generation. Failures always fail; listed findings fail only with
  # `strict: true`; notes never fail.
  class Report
    getter failures = [] of String
    getter listed = {} of String => Array(String)
    getter notes = [] of String

    def fail(location : String?, message : String) : Nil
      entry = location ? "#{location}: #{message}" : message
      @failures << entry unless @failures.includes?(entry)
    end

    def list(category : String, entry : String) : Nil
      entries = (@listed[category] ||= [] of String)
      entries << entry unless entries.includes?(entry)
    end

    def note(message : String) : Nil
      @notes << message unless @notes.includes?(message)
    end

    def failed?(strict : Bool) : Bool
      !@failures.empty? || (strict && @listed.any? { |_, entries| !entries.empty? })
    end

    def print(io : IO, strict : Bool) : Nil
      @failures.each { |failure| io.puts "error: #{failure}" }
      @listed.each do |category, entries|
        next if entries.empty?
        io.puts "#{strict ? "error" : "warning"}: #{category} (#{entries.size})"
        entries.each { |entry| io.puts "  #{entry}" }
      end
      @notes.each { |note| io.puts "note: #{note}" }
    end
  end
end
