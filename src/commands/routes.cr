require "option_parser"
require "path"
require "./app_program"

module Runcobo::Commands::Routes
  HELP = "Usage: cobo [--root PATH] routes [--require FILE] [--color | --no-color]"

  def self.run(path : String | Path, arguments = [] of String) : Int32
    root = Path[path.to_s].expand
    entry = nil.as(String?)
    color = STDOUT.tty? && !ENV.has_key?("NO_COLOR") && ENV["TERM"]? != "dumb"
    help = false
    OptionParser.parse(arguments) do |options|
      options.banner = HELP
      options.on("--require FILE", "Load a route registration file instead of the default application entry") { |file| entry = file }
      options.on("--color", "Always use terminal colors") { color = true }
      options.on("--no-color", "Print without terminal colors") { color = false }
      options.on("-h", "--help", "Show route command usage") { help = true }
      options.unknown_args do |args|
        raise ArgumentError.new("Unexpected route arguments: #{args.join(" ")}") unless args.empty?
      end
    end
    if help
      puts HELP
      return 0
    end
    AppProgram.run(root, entry, [] of String,
      "Runcobo::Commands::RouteTables.generate_route_tables(color: #{color}).each { |line| puts line }",
      command: "routes")
  end
end
