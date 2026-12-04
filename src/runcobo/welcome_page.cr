module Runcobo
  # The page a new application shows at `/` until it declares its first route.
  module WelcomePage
    DOCS = "https://runcobo.github.io/runcobo/"

    # Only a brand-new application shows the page: one whose routes all come
    # from Runcobo itself (such as /healthcheck). An application that serves
    # its own routes never exposes it.
    def self.serve?(request : HTTP::Request, routes : Array(Route) = Runcobo::Action::ROUTES) : Bool
      request.method == "GET" && request.path == "/" && routes.all?(&.action.starts_with?("Runcobo::"))
    end

    def self.render(response : HTTP::Server::Response) : Nil
      response.status_code = 200
      response.content_type = "text/html; charset=utf-8"
      response.print html
    end

    def self.html : String
      <<-HTML
      <!doctype html>
      <html lang="en">
      <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>Runcobo</title>
      <style>
        :root { --brand: #2b5fd9; --text: #1f2328; --muted: #59636e; --line: #d1d9e0; --bg: #ffffff; --soft: #f6f8fa; }
        @media (prefers-color-scheme: dark) {
          :root { --brand: #6f9bff; --text: #e6edf3; --muted: #9198a1; --line: #30363d; --bg: #0d1117; --soft: #161b22; }
        }
        * { box-sizing: border-box; }
        body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 32px 20px;
               background: var(--bg); color: var(--text);
               font: 16px/1.6 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif; }
        main { width: 100%; max-width: 560px; text-align: center; }
        h1 { margin: 20px 0 4px; font-size: 32px; letter-spacing: -0.02em; }
        .lead { margin: 0; color: var(--muted); }
        .versions { margin: 16px 0 32px; font: 13px/1.6 ui-monospace, SFMono-Regular, Menlo, monospace; color: var(--muted); }
        ol { margin: 0 0 32px; padding: 0; list-style: none; text-align: left; border: 1px solid var(--line); border-radius: 12px; overflow: hidden; }
        li { padding: 14px 18px; border-top: 1px solid var(--line); }
        li:first-child { border-top: 0; }
        li b { display: block; font-size: 15px; }
        code { font: 13px ui-monospace, SFMono-Regular, Menlo, monospace; background: var(--soft); padding: 2px 6px; border-radius: 6px; }
        pre { margin: 8px 0 0; padding: 12px 14px; background: var(--soft); border-radius: 8px; overflow-x: auto;
              font: 13px/1.5 ui-monospace, SFMono-Regular, Menlo, monospace; }
        nav { display: flex; gap: 12px; justify-content: center; flex-wrap: wrap; }
        nav a { padding: 8px 18px; border-radius: 20px; border: 1px solid var(--line); color: var(--text); text-decoration: none; font-weight: 600; font-size: 14px; }
        nav a.primary { background: var(--brand); border-color: var(--brand); color: #fff; }
        footer { margin-top: 32px; font-size: 13px; color: var(--muted); }
      </style>
      </head>
      <body>
      <main>
        <svg width="72" height="72" viewBox="0 0 64 64" aria-hidden="true">
          <defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#2b5fd9"/><stop offset="1" stop-color="#22b8cf"/></linearGradient></defs>
          <polygon points="32,3 58,18 58,46 32,61 6,46 6,18" fill="url(#g)"/>
          <polygon points="32,3 58,18 32,32 6,18" fill="#fff" fill-opacity=".28"/>
          <polygon points="32,32 58,18 58,46 32,61" fill="#000" fill-opacity=".12"/>
        </svg>
        <h1>You're on Runcobo!</h1>
        <p class="lead">Your application is running. Add an action to replace this page.</p>
        <p class="versions">Runcobo #{VERSION} &middot; Crystal #{Crystal::VERSION}</p>
        <ol>
          <li><b>Create your first action</b>
            <pre>src/actions/home/show_home.cr

      class Home::ShowHome &lt; BaseAction
        get "/"

        call do
          render_plain "Hello, world!"
        end
      end</pre></li>
          <li><b>Save the file</b> <code>cobo dev</code> rebuilds and restarts the server for you.</li>
        </ol>
        <nav>
          <a class="primary" href="#{DOCS}guide/quick-start">Quick Start</a>
          <a href="#{DOCS}guide/introduction">Guide</a>
          <a href="https://github.com/runcobo/runcobo">GitHub</a>
        </nav>
        <footer>This page appears only while the application has no routes.</footer>
      </main>
      </body>
      </html>
      HTML
    end
  end
end
