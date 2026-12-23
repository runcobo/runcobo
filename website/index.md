---
layout: home
title: Runcobo — Request to SQL. All typed.
titleTemplate: false

hero:
  name: Runcobo
  text: Request to SQL. All typed.
  tagline: Rails-style productivity at compiled speed. Write short actions, Jbuilder views and plain SQL. The Crystal compiler checks that they fit together.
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
      text: GitHub
      link: https://github.com/runcobo/runcobo
---

<div class="home-section home-first">

## One endpoint, four short files

<p class="home-lead">The action has a name. What it accepts, what it returns and the query it runs are plain files next to it, and the compiler connects them.</p>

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
db/
  queries/
    posts.sql
```

</div>
<div class="home-code">

::: code-group

```crystal [posts.cr]
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)          # typed, or a 422
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201                       # create_post.jbuilder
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
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

```sql [posts.sql]
-- name: CreatePost :one
INSERT INTO posts (title, body) VALUES (sqlc.arg(title), sqlc.arg(body))
RETURNING id, title, body, created_at, updated_at;
```

:::

</div>
</div>
</div>

<div class="home-section">

## Bad input stops at the door

<p class="home-lead">You write no error handling for this. The client gets every problem in one answer, with codes it can map to form fields.</p>

```console
$ curl localhost:3000/posts -H 'Authorization: Bearer secret' \
    -H 'Content-Type: application/json' -d '{"title":""}'

{"errors":[
  {"source":"request","path":["title"],"code":"filled","params":{}},
  {"source":"request","path":["body"],"code":"missing","params":{}}
]}
```

</div>

<div class="home-section">

## So do your own mistakes

<p class="home-lead">Each of these would otherwise fail while someone is using the app. Here it stops the build.</p>

<div class="card-grid">
<div class="card">

**A value that may be missing**

`store.get_post?` may return `nil`. Until you handle that, the app doesn't compile.

</div>
<div class="card">

**A renamed template or field**

Templates are compiled into the app, so a missing file or a wrong field name is a build error.

</div>
<div class="card">

**A misspelled column**

`cobo generate` checks each query against your migrations before it writes a method for it.

</div>
<div class="card">

**A missing translation**

A key that one of your languages lacks is a build error, not a blank on the page.

</div>
</div>

</div>

<div class="home-section">

## What's in the box

<div class="card-grid home-features">
<a class="card" href="./guide/contracts">
<img src="/icons/shield.svg" alt="" width="24" height="24">

**Contracts**

Path, query, form and JSON input, checked in one line and typed after it.

</a>
<a class="card" href="./guide/views">
<img src="/icons/layers.svg" alt="" width="24" height="24">

**Jbuilder views**

JSON the way Rails writes it. HTML with Water or ECR.

</a>
<a class="card" href="./guide/database">
<img src="/icons/database.svg" alt="" width="24" height="24">

**Type-safe SQL**

Write SQL, call typed methods. PostgreSQL, MySQL and SQLite.

</a>
<a class="card" href="./guide/openapi">
<img src="/icons/book.svg" alt="" width="24" height="24">

**Swagger UI**

OpenAPI documents built from your code and checked by your specs.

</a>
<a class="card" href="./guide/jobs">
<img src="/icons/queue.svg" alt="" width="24" height="24">

**Background jobs**

A queue in your own database, with a dashboard. No Redis.

</a>
<a class="card" href="./guide/realtime">
<img src="/icons/route.svg" alt="" width="24" height="24">

**Real-time**

Server-sent events and WebSockets, behind the same filters.

</a>
<a class="card" href="./guide/server">
<img src="/icons/server.svg" alt="" width="24" height="24">

**Production basics**

Request IDs, logs, rate limits, sessions, TLS and graceful shutdown.

</a>
<a class="card" href="./cli/">
<img src="/icons/terminal.svg" alt="" width="24" height="24">

**One CLI**

`cobo` runs the dev server, migrations, tests, a console and deploys.

</a>
</div>

</div>

<div class="home-section">

## Small and fast

<p class="home-lead">One native binary, with no VM or interpreter to warm up. Measured on the <a href="./guide/example">blog example</a>.</p>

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

<p class="home-lead">See the way you already know next to the Runcobo way.</p>

<div class="home-frameworks">
  <a href="./migrate/rails">Rails</a>
  <a href="./compare/laravel">Laravel</a>
  <a href="./compare/fastapi">FastAPI</a>
  <a href="./compare/spring-boot">Spring Boot</a>
  <a href="./compare/gin">Gin</a>
  <a href="./compare/axum">Axum</a>
</div>

</div>

<div class="home-section home-start">

## Try it now

With Crystal installed, this needs no database:

```sh
crystal init app notebook && cd notebook
```

```yaml [shard.yml]
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.7
```

```sh
shards install                   # also builds bin/cobo
bin/cobo init --database none    # turns it into a Runcobo app
bin/cobo dev                     # http://localhost:3000
```

[Build your first API →](/guide/quick-start){.home-cta}

</div>
