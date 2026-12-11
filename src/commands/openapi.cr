require "option_parser"
require "path"
require "http/client"
require "./app_program"
require "../openapi/config"

module Runcobo::Commands::OpenAPI
  HELP = "Usage: cobo [--root PATH] openapi [--check | --explain OPERATION_ID | --extract LOCALE | --vendor-ui] [--require FILE]"

  # Builds a temporary program from the application and writes the OpenAPI document
  # configured in config/openapi/openapi.yml. Needs neither a database nor tests.
  def self.run(path : String | Path, arguments = [] of String) : Int32
    root = Path[path.to_s].expand
    entry = nil.as(String?)
    help = false
    mode = "write"
    argument = nil.as(String?)
    OptionParser.parse(arguments) do |options|
      options.banner = HELP
      options.on("--require FILE", "Load a route registration file instead of the default application entry") { |file| entry = file }
      options.on("--check", "Fail when checks fail or the committed document is out of date") { mode = "check" }
      options.on("--explain OPERATION_ID", "Print where each part of one operation comes from") do |id|
        mode = "explain"
        argument = id
      end
      options.on("--extract LOCALE", "Add entries for untranslated texts to config/openapi/locales/LOCALE.yml") do |locale|
        mode = "extract"
        argument = locale
      end
      options.on("--vendor-ui", "Download the Swagger UI assets for /docs to swagger/ui/") { mode = "vendor-ui" }
      options.on("-h", "--help", "Show openapi command usage") { help = true }
      options.invalid_option { |option| raise ArgumentError.new("Unknown option for openapi: #{option}") }
      options.unknown_args do |args|
        raise ArgumentError.new("Unexpected openapi arguments: #{args.join(" ")}") unless args.empty?
      end
    end
    if help
      puts HELP
      return 0
    end
    unless Runcobo::OpenAPI::Config.enabled?(root)
      raise ArgumentError.new("OpenAPI is not enabled: #{Runcobo::OpenAPI::Config::PATH} does not exist. Run cobo add openapi first.")
    end
    return vendor_ui(root) if mode == "vendor-ui"
    AppProgram.run(root, entry, ["runcobo/openapi_generator"],
      "Runcobo::OpenAPI.generate(Path[#{root.to_s.inspect}], #{mode.inspect}, #{argument.inspect})", command: "openapi")
  end

  UI_FILES = %w(swagger-ui-bundle.js swagger-ui-standalone-preset.js swagger-ui.css)

  # Saves the Swagger UI assets so /docs works without the CDN.
  def self.vendor_ui(root : Path, base : String = "https://cdn.jsdelivr.net/npm/swagger-ui-dist@#{Runcobo::OpenAPI::SWAGGER_UI_VERSION}/") : Int32
    directory = root / "swagger/ui"
    Dir.mkdir_p(directory)
    UI_FILES.each do |name|
      response = HTTP::Client.get(base + name)
      raise ArgumentError.new("Downloading #{base}#{name} failed: HTTP #{response.status_code}") unless response.success?
      File.write(directory / name, response.body)
      puts "  create  swagger/ui/#{name}"
    end
    puts "Swagger UI #{Runcobo::OpenAPI::SWAGGER_UI_VERSION} saved; /docs now uses swagger/ui/"
    0
  end
end
