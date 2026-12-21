require "./database"
require "./dev_server"

module Runcobo::Tasks
  class Server
    def initialize(@database : Database)
    end

    def environment(inherited = ENV.to_h) : Hash(String, String)
      settings = @database.settings
      environment = inherited.dup
      environment["RUNCOBO_ENV"] = "development"
      if key = settings.secret_environment
        Dir.mkdir_p(@database.local)
        secret = @database.local / "development-secret"
        unless File.exists?(secret)
          temporary = File.tempfile(".development-secret.", ".tmp", dir: @database.local.to_s)
          begin
            temporary.print(Random::Secure.urlsafe_base64(48))
            temporary.close
            File.link(temporary.path, secret)
          rescue File::AlreadyExistsError
            # Another startup created the same local secret.
          ensure
            temporary.close unless temporary.closed?
            File.delete(temporary.path) if File.exists?(temporary.path)
          end
        end
        environment[key] = File.read(secret).strip
      end
      environment["DATABASE_URL"] = @database.database_url("development") if @database.settings.engine?
      settings.development_environment.each { |key, value| environment[key] ||= value }
      if key = settings.public_base_environment
        environment[key] ||= "http://#{environment["HOST"]}:#{environment["PORT"]}"
      end
      environment
    end

    def run
      env = environment
      setup(env)
      DevServer.new(@database.settings, env).run
    end

    # Prepares the development database, which seeds it when this creates it.
    def setup(env : Hash(String, String)) : Nil
      @database.prepare("development", env) if @database.settings.engine?
    end
  end
end
