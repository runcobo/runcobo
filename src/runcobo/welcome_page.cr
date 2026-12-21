require "./environment"

module Runcobo
  # The page `GET /` shows in development while no action answers it.
  module WelcomePage
    DOCS = "https://runcobo.github.io/runcobo/"
    REPO = "https://github.com/runcobo/runcobo"

    # Only reached for a request no route matched, so an application with its
    # own `get "/"` never shows it. Outside development `GET /` stays a 404.
    def self.serve?(request : HTTP::Request, development : Bool = Runcobo.development?) : Bool
      development && request.method == "GET" && request.path == "/"
    end

    def self.render(response : HTTP::Server::Response) : Nil
      response.status_code = 200
      response.content_type = "text/html; charset=utf-8"
      response.print html
    end

    # :nodoc:
    # The page as the docs embed it in an iframe: links open in the docs window,
    # since GitHub refuses to be framed. See scripts/welcome_page.cr.
    def self.embeddable_html : String
      html.sub("<head>", %(<head>\n<base target="_top">))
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
        :root { --brand: #2b5fd9; --text: #1f2328; --muted: #59636e; --line: #d1d9e0; --bg: #ffffff; --soft: #f6f8fa;
                --kw: #cf222e; --type: #8250df; --fn: #6639ba; --str: #0a3069; --comment: #59636e; }
        @media (prefers-color-scheme: dark) {
          :root { --brand: #6f9bff; --text: #e6edf3; --muted: #9198a1; --line: #30363d; --bg: #0d1117; --soft: #161b22;
                  --kw: #ff7b72; --type: #d2a8ff; --fn: #d2a8ff; --str: #a5d6ff; --comment: #9198a1; }
        }
        * { box-sizing: border-box; }
        body { margin: 0; min-height: 100vh; display: grid; place-items: center; grid-template-columns: minmax(0, 1fr); padding: 32px 20px;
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
        .kw { color: var(--kw); } .type { color: var(--type); } .fn { color: var(--fn); }
        .str { color: var(--str); } .comment { color: var(--comment); font-style: italic; }
        nav { display: flex; gap: 12px; justify-content: center; flex-wrap: wrap; }
        nav a { padding: 8px 18px; border-radius: 20px; border: 1px solid var(--line); color: var(--text); text-decoration: none; font-weight: 600; font-size: 14px; }
        nav a.primary { background: var(--brand); border-color: var(--brand); color: #fff; }
        .star { margin: 24px 0 0; font-size: 14px; color: var(--muted); }
        .star a { color: var(--brand); font-weight: 600; text-decoration: none; }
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
        <p class="lead">Your application is running.</p>
        <p class="versions">Runcobo #{VERSION} &middot; Crystal #{Crystal::VERSION}</p>
        <ol>
          <li><b>Create your first action</b>
            <pre><span class="comment"># src/actions/home/show_home.cr</span>
      <span class="kw">class</span> <span class="type">Home::ShowHome</span> &lt; <span class="type">BaseAction</span>
        <span class="fn">get</span> <span class="str">"/"</span>

        <span class="fn">call</span> <span class="kw">do</span>
          <span class="fn">render_plain</span> <span class="str">"Hello, world!"</span>
        <span class="kw">end</span>
      <span class="kw">end</span></pre></li>
          <li><b>Save the file</b> <code>cobo dev</code> rebuilds and restarts the server for you.</li>
        </ol>
        <nav>
          <a class="primary" href="#{DOCS}guide/quick-start">Quick Start</a>
          <a href="#{DOCS}guide/cheatsheet">Cheat Sheet</a>
          <a href="#{DOCS}guide/introduction">Guide</a>
          <a href="#{REPO}">&#9733; Star on GitHub</a>
        </nav>
        <p class="star">Enjoying Runcobo? A <a href="#{REPO}">star on GitHub</a> helps other developers find it.</p>
        <footer>Shown in development until an action answers <code>GET /</code>.</footer>
      </main>
      </body>
      </html>
      HTML
    end
  end
end
