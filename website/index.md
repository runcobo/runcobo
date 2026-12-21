---
layout: home
title: Runcobo — Request to SQL. All typed.
titleTemplate: false

hero:
  name: Runcobo
  text: Request to SQL. All typed.
  tagline: A compiled web framework for Crystal. Typed request contracts, checked SQL and OpenAPI docs from the same types.
  image:
    src: /logo.svg
    alt: Runcobo
  actions:
    - theme: brand
      text: Get Started
      link: /guide/quick-start
    - theme: alt
      text: Why Runcobo?
      link: /guide/introduction
    - theme: alt
      text: Cheat Sheet
      link: /guide/cheatsheet
    - theme: alt
      text: ★ Star on GitHub
      link: https://github.com/runcobo/runcobo

features:
  - icon: { src: /icons/route.svg, width: 24, height: 24, wrap: true }
    title: Routes live with actions
    details: Each action declares its own route. No central routes file to keep in sync.
    link: /guide/routing
  - icon: { src: /icons/shield.svg, width: 24, height: 24, wrap: true }
    title: Typed input
    details: One validate call checks the request. You get typed values; clients get a structured 422.
    link: /guide/contracts
  - icon: { src: /icons/layers.svg, width: 24, height: 24, wrap: true }
    title: Compile-time views
    details: JSON and HTML templates are compiled into your binary. A missing template is a build error.
    link: /guide/views
  - icon: { src: /icons/database.svg, width: 24, height: 24, wrap: true }
    title: SQL-first data access
    details: crsql turns the SQL you write into typed Crystal methods — on PostgreSQL, MySQL or SQLite.
    link: /guide/database
  - icon: { src: /icons/server.svg, width: 24, height: 24, wrap: true }
    title: Production-ready server
    details: Request IDs, logging, error handling, rate limits, uploads, server-sent events, WebSockets, TLS and graceful shutdown.
    link: /guide/server
  - icon: { src: /icons/terminal.svg, width: 24, height: 24, wrap: true }
    title: One CLI
    details: cobo runs the dev server, database, migrations, code generation and tests.
    link: /cli/
---

<div class="home-section">

## One endpoint, one folder

<p class="home-lead">The route, the input it accepts, the logic and the response sit side by side — open one folder and the whole endpoint is in front of you.</p>

<div class="home-split">
<div class="home-tree">

```tree
src/actions/posts/
  create_post.cr
  create_post_contract.cr
  create_post.jbuilder
  show_post.cr
  show_post_contract.cr
  show_post.jbuilder
  partials/
    post.jbuilder
```

</div>
<div class="home-code">

::: code-group

```crystal [create_post.cr]
class Posts::CreatePost < Blog::AdminAction
  post "/posts"

  call do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

```crystal [create_post_contract.cr]
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
  end
end
```

```crystal [create_post.jbuilder]
json.partial! "posts/partials/post", post: post
```

```crystal [partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

:::

</div>
</div>
</div>

<div class="home-section">

## How a request flows

<p class="home-lead">Every action reads the same way, top to bottom.</p>

<Flow>
  <FlowStep title="Match the route" code='post "/posts"' />
  <FlowStep title="Run before filters" code="before authenticate" note="No admin token? A 401 goes back and call never runs." />
  <FlowStep title="Validate input" code="validate(CreatePostContract)" note="Invalid? A 422 goes back and call stops." />
  <FlowStep title="Run your logic" code="store.create_post(...)" note="A typed method generated from SQL." />
  <FlowStep title="Render" code="create_post.jbuilder" note="Compiled into the binary." />
</Flow>

</div>

<div class="home-section home-start">

## Start in a minute

```sh
crystal init app blog
cd blog
```

```yaml [shard.yml]
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.5
```

```sh
shards install       # also builds bin/cobo
bin/cobo init        # turns it into a Runcobo app
bin/cobo dev         # http://localhost:3000
```

[Read the installation guide →](/guide/installation){.home-cta}

</div>
