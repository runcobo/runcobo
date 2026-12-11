require "./runcobo/version"
require "./commands/*"
require "./tasks"

module Runcobo::Cli
  def self.run(arguments = ARGV)
    args = arguments.dup
    root = Path[Dir.current]
    if args.first? == "--root"
      args.shift
      root = Path[args.shift? || raise ArgumentError.new("--root requires a path")].expand
    end
    case args.first?
    when "--version", "-v", "version"
      raise ArgumentError.new("Unexpected arguments") unless args.size == 1
      puts "Runcobo #{Runcobo::VERSION}"
    when nil, "--help", "-h", "help"
      puts "Usage: cobo [--root PATH] COMMAND [arguments...]"
      puts "  routes                      Print application routes"
      puts "  openapi                     Write the OpenAPI document configured in config/openapi/openapi.yml"
      puts "  version                     Print the framework version"
      puts Tasks::Command::HELP
    when "routes"
      exit Commands::Routes.run(root, args[1..])
    when "openapi"
      exit Commands::OpenAPI.run(root, args[1..])
    else
      result = Tasks::Command.run(args, root)
      exit result.exit_code if result.is_a?(Tasks::Result) && result.exit_code != 0
    end
  end
end

begin
  Runcobo::Cli.run
rescue ex
  STDERR.puts(ex.message)
  exit(ex.is_a?(Runcobo::Tasks::CommandError) && ex.exit_code > 0 ? ex.exit_code : 1)
end
