require "path"

# Builds and runs a temporary program that loads the application's route registration
# file without starting the server, then runs `code`. Used by `cobo routes` and
# `cobo openapi`.
module Runcobo::Commands::AppProgram
  def self.run(root : Path, entry : String?, requires : Array(String), code : String, *, command : String) : Int32
    raise ArgumentError.new("Project directory does not exist: #{root}") unless Dir.exists?(root)
    source = if file = entry
               Path[file].expand(root)
             else
               %w(src/app.cr src/runcobo.cr).map { |file| root / file }.find { |file| File.file?(file) }
             end
    unless source && File.file?(source)
      raise ArgumentError.new("No route registration file found. Create src/app.cr or use cobo #{command} --require FILE; the file should register actions without starting the server.")
    end

    temporary = File.tempfile(".cobo-#{command}-", ".cr", dir: root.to_s)
    begin
      temporary.puts "require #{("./" + source.relative_to(root).to_s).inspect}"
      if entry.nil? && source == root / "src/runcobo.cr"
        %w(actions contracts).each do |folder|
          temporary.puts "require \"./src/#{folder}/**\"" if Dir.exists?(root / "src" / folder)
        end
      end
      requires.each { |file| temporary.puts "require #{file.inspect}" }
      temporary.puts code
      temporary.close
      Process.run("crystal", ["run", temporary.path], chdir: root.to_s, output: STDOUT, error: STDERR).exit_code
    ensure
      temporary.close unless temporary.closed?
      File.delete(temporary.path) if File.exists?(temporary.path)
    end
  end
end
