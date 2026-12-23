---
layout: home
title: Runcobo — Request to SQL. All typed.
titleTemplate: false

hero:
  name: Runcobo
  text: Request to SQL. All typed.
  tagline: Rails-style productivity at compiled speed. Typed actions, Jbuilder views, Swagger UI from your code and type-safe SQL, all checked by the compiler.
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
  - icon: { src: /icons/shield.svg, width: 24, height: 24, wrap: true }
    title: Typed actions
    details: One short block per endpoint, with its route, its filters and a typed input contract. Your code gets typed values; bad input gets a structured 422 automatically.
    link: /guide/contracts
  - icon: { src: /icons/layers.svg, width: 24, height: 24, wrap: true }
    title: Jbuilder views
    details: Write JSON the way you do in Rails, and HTML with Water or ECR. Templates are compiled in, so a missing one fails the build, not a request.
    link: /guide/views
  - icon: { src: /icons/book.svg, width: 24, height: 24, wrap: true }
    title: Swagger UI from your code
    details: OpenAPI is generated from your actions, contracts and templates, with Swagger UI at /docs. Your API docs can't drift from your code.
    link: /guide/openapi
  - icon: { src: /icons/database.svg, width: 24, height: 24, wrap: true }
    title: Type-safe SQL
    details: Write plain SQL and get typed Crystal methods for PostgreSQL, MySQL or SQLite. A misspelled column fails the build, not production.
    link: /guide/database
  - icon: { src: /icons/server.svg, width: 24, height: 24, wrap: true }
    title: Production-ready
    details: Request IDs, structured logs, error handling, rate limits, uploads, server-sent events, WebSockets, TLS and graceful shutdown, all built in.
    link: /guide/server
  - icon: { src: /icons/terminal.svg, width: 24, height: 24, wrap: true }
    title: One CLI, end to end
    details: cobo sets up the app, runs a dev server that rebuilds on save, manages the database and migrations, generates code, runs tests and writes deploy scripts.
    link: /cli/
---

<div class="home-section">

## One area, one class

<p class="home-lead">An area's endpoints read top to bottom in one file. Each has a name, and its input and its response are found by it.</p>

<div class="home-split">
<div class="home-tree">

```tree
src/
  actions/
    posts.cr
  contracts/
    posts/
      create_post_contract.cr
  views/
    posts/
      create_post.jbuilder
      partials/
        post.jbuilder
```

</div>
<div class="home-code">

::: code-group

```crystal [posts.cr]
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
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

<p class="home-lead">Every action reads top to bottom, in the same order.</p>

<Flow>
  <FlowStep title="Match the route" code='post "/posts"' />
  <FlowStep title="Run before filters" code="before authenticate" note="No admin token? It answers 401 and the action never runs." />
  <FlowStep title="Validate input" code="validate(CreatePostContract)" note="Invalid input? It answers 422 and the action stops." />
  <FlowStep title="Run your logic" code="store.create_post(...)" note="A typed method generated from SQL." />
  <FlowStep title="Render" code="create_post.jbuilder" note="Compiled into the binary." />
</Flow>

</div>

<div class="home-section">

## Small and fast

<p class="home-lead">One native binary, with no VM or interpreter to warm up. Measured on the blog example.</p>

<div class="home-stats">
  <div class="home-stat"><div class="home-stat-label">Binary size</div><div class="home-stat-value">2.2 MB</div></div>
  <div class="home-stat"><div class="home-stat-label">Startup time</div><div class="home-stat-value">~10 ms</div></div>
  <div class="home-stat"><div class="home-stat-label">Idle memory</div><div class="home-stat-value">~5 MB</div></div>
  <div class="home-stat"><div class="home-stat-label">Requests/s on one CPU core (2 SQL queries each)</div><div class="home-stat-value">~36K</div></div>
</div>

<p class="home-note">Release build with request logging on, Apple M4 (macOS). Startup is timed from launch until the server accepts a connection; throughput is measured with <code>ab -k</code> and 20 connections against PostgreSQL on the same machine. Your numbers will differ; these show the order of magnitude.</p>

</div>

<div class="home-section">

## Coming from another framework?

<p class="home-lead">Each cheat sheet puts the way you already know next to the Runcobo way.</p>

<div class="home-frameworks">
  <a href="./compare/rails">Rails</a>
  <a href="./compare/laravel">Laravel</a>
  <a href="./compare/fastapi">FastAPI</a>
  <a href="./compare/spring-boot">Spring Boot</a>
  <a href="./compare/gin">Gin</a>
  <a href="./compare/axum">Axum</a>
</div>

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
    version: ~> 3.7
```

```sh
shards install       # also builds bin/cobo
bin/cobo init        # turns it into a Runcobo app
bin/cobo dev         # http://localhost:3000
```

[Read the installation guide →](/guide/installation){.home-cta}

</div>
