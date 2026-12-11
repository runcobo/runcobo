require "yaml"

module Runcobo::Tasks
  # Turns OpenAPI on: writes config/openapi/openapi.yml and the swagger/ directory for
  # generated documents. Existing files are kept.
  class OpenAPISetup
    TEMPLATE = {{ read_file("#{__DIR__}/templates/openapi/openapi.yml") }}
    AGENTS   = {{ read_file("#{__DIR__}/templates/openapi/AGENTS.md") }}

    @name : String

    def initialize(@root : Path, @output : IO = STDOUT)
      shard = @root / "shard.yml"
      raise ArgumentError.new("Run cobo add openapi in a project directory (shard.yml not found)") unless File.file?(shard)
      @name = YAML.parse(File.read(shard))["name"]?.try(&.as_s?) || raise ArgumentError.new("shard.yml has no name")
    end

    def files : Hash(String, String)
      {
        "config/openapi/openapi.yml" => TEMPLATE.gsub("{{title}}", title),
        "swagger/.gitkeep"           => "",
      }
    end

    def run
      files.each do |path, content|
        target = @root / path
        if File.exists?(target)
          @output.puts "  skip    #{path} (exists)"
          next
        end
        Dir.mkdir_p(target.parent)
        File.write(target, content)
        @output.puts "  create  #{path}"
      end
      agents = @root / "AGENTS.md"
      if File.file?(agents)
        if File.read(agents).includes?("\n## OpenAPI\n")
          @output.puts "  skip    AGENTS.md (has an OpenAPI section)"
        else
          File.open(agents, "a") { |file| file.print(AGENTS) }
          @output.puts "  append  AGENTS.md"
        end
      end
      @output.puts
      @output.puts "Next: describe actions, contracts and templates with openapi blocks, then run bin/cobo openapi"
    end

    private def title : String
      @name.split(/[-_]/).map(&.capitalize).join(" ") + " API"
    end
  end
end
