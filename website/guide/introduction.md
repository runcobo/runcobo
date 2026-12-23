---
description: What Runcobo is — a compiled web framework for Crystal, typed from request to SQL — and the ideas behind it.
---

# What is Runcobo?

Runcobo is a **compiled web framework for [Crystal](https://crystal-lang.org)**, typed from the request to the SQL. It ships everything you need to go from a first route to a production deploy — typed input validation, JSON and HTML views, sessions, uploads, server-sent events and WebSockets, static files, logging and error handling, plus a toolchain for databases, migrations and SQL code generation.

It's built around one idea: **an endpoint is found by its name** — the route and logic, the input it accepts and its response each have one place, and the name leads from one to the next.

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

`post "/posts"` says where the endpoint lives, `validate` what it accepts, and `render` what it returns. Its name, `:create_post`, leads to the rest:

- `CreatePostContract` (in `src/contracts/posts/create_post_contract.cr`) declares the fields the endpoint accepts and their types — [Request Contracts](/guide/contracts).
- `render` sends `src/views/posts/create_post.jbuilder`, which lists the response fields — [Views](/guide/views).
- `store.create_post` is a typed method generated from a SQL query — [Database Access](/guide/database).
- `before: authenticate` runs a [filter](/guide/filters) that checks the admin token first. It's defined in `Blog::BaseAction`, the application's base class for every action — [Project Structure](/guide/project-structure#blog-baseaction).

This example comes from [`examples/blog`](/guide/example), a complete application in the Runcobo repository.

## Core ideas

<div class="card-grid">
<div class="card">

**One area, one class**

The endpoints of an area are one class; contracts and templates have folders of their own. Run [`cobo routes`](/cli/#cobo-routes) to find the code behind any URL.

</div>
<div class="card">

**Typed input at the boundary**

The first line of an action [validates](/guide/contracts) the request. After it, `input.title` is a `String`; bad requests get a `422`.

</div>
<div class="card">

**Checked by the compiler**

Contracts, templates and layouts compile into your binary. A missing template is a build error, not an incident.

</div>
<div class="card">

**SQL-first data access**

[crsql](/guide/database) turns the SQL you write into typed methods for PostgreSQL, MySQL or SQLite.

</div>
<div class="card">

**One way to do each thing**

One way to read input, one way to render, one way to pass dependencies — so every Runcobo app reads the same.

</div>
<div class="card">

**Explicit wiring**

Middleware is a plain array you can read and reorder. Dependencies reach actions through the request context, not globals.

</div>
</div>

## What's in the box

| Area | What you get |
| --- | --- |
| [Routing](/guide/routing) | Routes declared on actions, typed path parameters, custom HTTP methods, route listing |
| Input | [Request contracts](/guide/contracts) for path, query, form and JSON input — types, constraints, nested objects, cross-field rules |
| Uploads | [Multipart uploads](/guide/uploads) with size, file and field limits, atomic saving and automatic cleanup |
| Output | [JSON, text, files, redirects, empty responses](/guide/responses) |
| Real-time | [Server-sent events and WebSockets](/guide/realtime), with filters and validation before the connection opens, and clean shutdown |
| Views | Compile-time [Jbuilder](https://github.com/shootingfly/jbuilder) (JSON), [Water](https://github.com/shootingfly/water) and [ECR](/guide/views#ecr) (HTML) templates, with layouts and partials |
| Sessions | [Typed sessions and cookies](/guide/cookies) in encrypted cookies, with cross-site checks |
| [Security](/guide/security) | Per-action [rate limiting](/guide/security#rate-limiting), request body limits, CORS |
| [Server](/guide/server) | Request IDs, structured logging, [error handling](/guide/errors) with `rescue_from` and a circuit breaker, static files, graceful shutdown, TLS, trusted proxies |
| More | [Translations](/guide/i18n), [OpenAPI documents](/guide/openapi), [pagination](/guide/pagination) by page or cursor, [background jobs](/guide/jobs) with Slate |
| Database tooling | Local databases for PostgreSQL, MySQL and SQLite, SQL migrations with [verified rollbacks](/cli/database#verifying-migrations), staging/production migration commands |
| Data access | [crsql](/guide/database): typed query methods [generated](/cli/codegen) from SQL for PostgreSQL, MySQL and SQLite, with a CI check |
| [Tooling](/cli/) | One CLI, `cobo`: dev server, console, script runner, project tasks, test runner |
| [Testing](/guide/testing) | In-memory request specs, and `runcobo/testing` for real servers, event streams and WebSockets |

## Next steps

<div class="card-grid">
<a class="card link" href="./installation">

**Install** →

Add Runcobo to a project.

</a>
<a class="card link" href="./quick-start">

**Quick Start** →

Build a JSON API in five minutes.

</a>
<a class="card link" href="./project-structure">

**Project Structure** →

See how a full application is laid out.

</a>
<a class="card link" href="./example">

**Example** →

Read a complete blog application.

</a>
<a class="card link" href="../compare/rails">

**Coming from another framework?** →

Cheat sheets for Rails, Spring Boot, FastAPI, Gin, Laravel and Axum.

</a>
<a class="card link" href="../faq">

**FAQ** →

Quick answers to common questions.

</a>
</div>
