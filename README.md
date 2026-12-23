<p align="center">
  <a href="https://runcobo.github.io/runcobo/">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="website/public/logo-wordmark-dark.svg">
      <img src="website/public/logo-wordmark.svg" alt="Runcobo" height="64">
    </picture>
  </a>
</p>

<p align="center"><b>Request to SQL. All typed.</b></p>

[![Crystal CI](https://github.com/runcobo/runcobo/actions/workflows/crystal.yml/badge.svg)](https://github.com/runcobo/runcobo/actions/workflows/crystal.yml)
[![Latest release](https://img.shields.io/github/release/runcobo/runcobo.svg?style=flat-square)](https://github.com/runcobo/runcobo/releases)
[![Docs](https://img.shields.io/badge/docs-online-blue.svg?style=flat-square)](https://runcobo.github.io/runcobo/)
[![API docs](https://img.shields.io/badge/api_docs-online-brightgreen.svg?style=flat-square)](https://runcobo.github.io/runcobo/api/)

**Rails-style productivity at compiled speed.** Runcobo is a web framework for
[Crystal](https://crystal-lang.org), a language that reads like Ruby and compiles to
native code. You write short actions, Jbuilder views and plain SQL. The compiler checks
that they fit together, and you ship one small binary.

[Quick Start](https://runcobo.github.io/runcobo/guide/quick-start) ·
[Guide](https://runcobo.github.io/runcobo/guide/introduction) ·
[Tutorial: a blog](https://runcobo.github.io/runcobo/guide/example) ·
[Cheat Sheet](https://runcobo.github.io/runcobo/guide/cheatsheet)

## An endpoint, start to finish

An endpoint has a route, a name and a block:

```crystal
# src/actions/posts.cr
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

Its name leads to what it accepts:

```crystal
# src/contracts/posts/create_post_contract.cr
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
  end
end
```

and to what it returns:

```ruby
# src/views/posts/create_post.jbuilder
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339
```

`store.create_post` is a method Runcobo generated from your SQL:

```sql
-- db/queries/posts.sql
-- name: CreatePost :one
INSERT INTO posts (title, body) VALUES (sqlc.arg(title), sqlc.arg(body))
RETURNING id, title, body, created_at, updated_at;
```

A bad request never reaches your code. The client gets every problem at once:

```console
$ curl localhost:3000/posts -H 'Authorization: Bearer secret' -H 'Content-Type: application/json' -d '{"title":""}'
{"errors":[
  {"source":"request","path":["title"],"code":"filled","params":{}},
  {"source":"request","path":["body"],"code":"missing","params":{}}
]}
```

The code comes from the [blog example](examples/blog), a complete application with a database,
token authentication, JSON and HTML pages, translations and specs.

## Mistakes show up early

| When you | You find out |
| --- | --- |
| use a value that may be `nil` as if it were there | when you compile |
| rename a template, or read a field it doesn't have | when you compile |
| misspell a column in a query | when you run `cobo generate`, before you compile |
| miss a translation in one language | when you compile |
| answer with a status your OpenAPI document doesn't list, or a field of another type | when you run the specs |

## What's included

- **Input:** [contracts](https://runcobo.github.io/runcobo/guide/contracts) for path, query, form and JSON, and [file uploads](https://runcobo.github.io/runcobo/guide/uploads).
- **Output:** [Jbuilder, Water and ECR](https://runcobo.github.io/runcobo/guide/views) templates, files, redirects, [server-sent events and WebSockets](https://runcobo.github.io/runcobo/guide/realtime).
- **Database:** [typed methods from SQL](https://runcobo.github.io/runcobo/guide/database), migrations and local databases for PostgreSQL, MySQL and SQLite.
- **API docs:** [OpenAPI and Swagger UI](https://runcobo.github.io/runcobo/guide/openapi), built from your code and checked by your specs.
- **Background jobs:** [a queue in your own database](https://runcobo.github.io/runcobo/guide/jobs), with a dashboard and no Redis.
- **Production:** [sessions](https://runcobo.github.io/runcobo/guide/cookies), [rate limits, CORS](https://runcobo.github.io/runcobo/guide/security), [logs with request IDs](https://runcobo.github.io/runcobo/guide/logging), [error handling](https://runcobo.github.io/runcobo/guide/errors), [translations](https://runcobo.github.io/runcobo/guide/i18n), graceful shutdown and [deploy scripts](https://runcobo.github.io/runcobo/guide/deployment).
- **One tool:** [`cobo`](https://runcobo.github.io/runcobo/cli/) sets up the project, runs a dev server that rebuilds on save, and handles databases, tests and deploys.

## Install

You need Crystal >= 1.22.0 and < 2.0.0. Create a project:

```sh
crystal init app blog && cd blog
```

Add Runcobo to `shard.yml`:

```yaml
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.7
```

Then:

```sh
shards install                      # also builds bin/cobo
bin/cobo init --database none       # or postgresql (the default), mysql, sqlite
bin/cobo dev                        # http://localhost:3000
```

The [Quick Start](https://runcobo.github.io/runcobo/guide/quick-start) builds a small JSON API from here, without a database. With one, you also need sqlc: see [Installation](https://runcobo.github.io/runcobo/guide/installation).

## Small and fast

Measured on the [blog example](examples/blog), built with `--release`, with request logging on
and the server on a single CPU core (Crystal's default):

| | |
| --- | --- |
| Binary size | 2.2 MB |
| Startup time | ~10 ms |
| Idle memory | ~5 MB (~15 MB under load) |
| `GET /healthcheck` | ~120,000 requests/s |
| `GET /posts/1` (2 PostgreSQL queries and a Jbuilder view) | ~36,000 requests/s |
| `bin/cobo dev`, restart with no changes / rebuild after a save | ~0.2 s / ~2 s |

Apple M4 (macOS). Startup is timed from launch until the server accepts a connection;
throughput is measured with `ab -k` and 20 to 50 connections against PostgreSQL on the same
machine, with a pool of 20. Your numbers will differ; these show the order of magnitude.

## Coming from another framework?

There's a [migration guide for Rails](https://runcobo.github.io/runcobo/migrate/rails), and a cheat sheet for
[Laravel](https://runcobo.github.io/runcobo/compare/laravel),
[FastAPI](https://runcobo.github.io/runcobo/compare/fastapi),
[Spring Boot](https://runcobo.github.io/runcobo/compare/spring-boot),
[Gin](https://runcobo.github.io/runcobo/compare/gin) and
[Axum](https://runcobo.github.io/runcobo/compare/axum).

## Contributing

Bug reports and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers the setup
and the checks to run. The manual's source is in [`website/`](website), and changes are listed in the
[changelog](CHANGELOG.md).

Created and maintained by [Shootingfly](https://github.com/shootingfly). Released under the [MIT License](LICENSE).
