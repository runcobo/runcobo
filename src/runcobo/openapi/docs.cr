{% if flag?(:runcobo_dev) %}
  require "http/server"
  require "html"
  require "../../openapi/config"

  module Runcobo::OpenAPI
    # Swagger UI at /docs, built into development servers only (`cobo dev` compiles
    # with `-Druncobo_dev` while OpenAPI is on). It shows the documents `cobo openapi`
    # wrote, using the assets in swagger/ui/ when `cobo openapi --vendor-ui` saved them
    # and the CDN otherwise. Application routes at /docs take precedence.
    module Docs
      CDN      = "https://cdn.jsdelivr.net/npm/swagger-ui-dist@#{SWAGGER_UI_VERSION}/"
      UI_DIR   = "swagger/ui"
      UI_FILES = {
        "swagger-ui-bundle.js"            => "text/javascript",
        "swagger-ui-standalone-preset.js" => "text/javascript",
        "swagger-ui.css"                  => "text/css",
      }

      # Serves the request when it is for /docs; false otherwise.
      def self.serve(context : HTTP::Server::Context, root : Path = Path[Dir.current]) : Bool
        request = context.request
        return false unless request.method == "GET"
        path = request.path
        return false unless path == "/docs" || path.starts_with?("/docs/")
        response = context.response
        return false unless Config.enabled?(root)
        documents = documents(root)
        case rest = path.lchop("/docs").lchop('/')
        when ""
          response.content_type = "text/html; charset=utf-8"
          response.print(page(documents, File.file?(root / UI_DIR / "swagger-ui-bundle.js")))
        when .starts_with?("documents/")
          index = rest.lchop("documents/").to_i?
          document = index.try { |i| documents[i]? } || return not_found(response, "No such document")
          file = root / document[1]
          return not_found(response, "#{document[1]} does not exist; run bin/cobo openapi") unless File.file?(file)
          response.content_type = file.extension == ".json" ? "application/json" : "application/yaml"
          response.print(File.read(file))
        when .starts_with?("ui/")
          name = rest.lchop("ui/")
          type = UI_FILES[name]? || return not_found(response, "Not found")
          file = root / UI_DIR / name
          return not_found(response, "#{UI_DIR}/#{name} does not exist; run bin/cobo openapi --vendor-ui") unless File.file?(file)
          response.content_type = type
          response.print(File.read(file))
        else
          return not_found(response, "Not found")
        end
        true
      rescue error : Error
        context.response.status = :internal_server_error
        context.response.content_type = "text/plain; charset=utf-8"
        context.response.print(error.message)
        true
      end

      # Name and file of every document in every locale. The main document is left out
      # when `cobo openapi` didn't write it because it has no operations.
      def self.documents(root : Path) : Array(Tuple(String, String))
        config = Config.load(root)
        config.documents.flat_map do |document|
          config.locales.compact_map do |locale|
            path = document.output_for(locale, config.locale)
            next if document.name.nil? && config.documents.size > 1 && !File.file?(root / path)
            name = document.name || "main"
            name = "#{name} (#{locale})" if config.locales.size > 1
            {name, path}
          end
        end
      end

      private def self.page(documents : Array(Tuple(String, String)), local : Bool) : String
        assets = local ? "/docs/ui/" : CDN
        urls = documents.map_with_index { |(name, _), index| {name: name, url: "/docs/documents/#{index}"} }
        <<-HTML
          <!DOCTYPE html>
          <html lang="en">
          <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>API documentation</title>
            <link rel="stylesheet" href="#{HTML.escape(assets)}swagger-ui.css">
          </head>
          <body>
            <div id="swagger-ui"></div>
            <script src="#{HTML.escape(assets)}swagger-ui-bundle.js"></script>
            <script src="#{HTML.escape(assets)}swagger-ui-standalone-preset.js"></script>
            <script>
              window.ui = SwaggerUIBundle({dom_id: "#swagger-ui", urls: #{urls.to_json.gsub("</", "<\\/")}, layout: "StandaloneLayout",
                presets: [SwaggerUIBundle.presets.apis, SwaggerUIStandalonePreset], deepLinking: true});
            </script>
          </body>
          </html>
          HTML
      end

      private def self.not_found(response : HTTP::Server::Response, message : String) : Bool
        response.status = :not_found
        response.content_type = "text/plain; charset=utf-8"
        response.print(message)
        true
      end
    end
  end
{% end %}
