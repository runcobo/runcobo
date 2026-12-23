---
description: What Runcobo is, what it feels like to use, what you give up, and whether it fits your project.
---

# Why Runcobo?

Runcobo is a web framework for [Crystal](https://crystal-lang.org), a language that reads like Ruby and compiles to native code. It gives you the short, conventional code of Rails, and a compiler that checks the whole path from the request to the SQL.

Here is an endpoint from the [example blog](/guide/example):

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end
end
```

You can read it without knowing the framework. Check who is asking, check the input, save the post, send it back.

## One name, everything else follows

The only name you choose is `:create_post`. It leads to the rest:

| In the action | Where it is |
| --- | --- |
| `validate(CreatePostContract)` | [`src/contracts/posts/create_post_contract.cr`](/guide/contracts): the fields the client may send |
| `render` | [`src/views/posts/create_post.jbuilder`](/guide/views): the JSON that goes back |
| `store.create_post` | [`db/queries/posts.sql`](/guide/database): a SQL query named `CreatePost` |
| `before: authenticate` | [`src/actions/base_action.cr`](/guide/filters): a method all your actions share |

There is no routes file to keep in step, no model layer in between and nothing to register.

## What the compiler does for you

**Input has types.** After `validate`, `input.title` is a `String`. If the client sent something else, it already got a `422` that lists every problem, and the rest of the block never ran.

**Database rows have types.** `cobo generate` checks each query against your migrations and writes a method for it. `store.get_post?(id: 1)` returns a row or `nil`, and Crystal won't compile code that forgets the `nil`.

**Templates have types too.** They are compiled into your app. A missing file or a field that no longer exists stops the build.

The result is one executable. The server needs no runtime, no `views` folder and no gems.

## What you give up

Every framework is a trade. These are Runcobo's:

- **You write SQL.** There are no models or associations. Even simple reads and writes are a query in a file. In return, every query that runs is one you can see. [More on this trade](/guide/query-recipes#what-sql-first-costs).
- **You wait for the compiler.** `cobo dev` rebuilds after each save, which took about 2 seconds for the example blog on an Apple M4. If the new code doesn't compile, the old version keeps running.
- **You'll find fewer libraries.** Crystal has a smaller ecosystem than Ruby, Python or Go. The [Rails component map](/migrate/rails-map) shows, gem by gem, what exists and what you'd write yourself.
- **It's young.** Minor releases can still change defaults, so read the [changelog](https://github.com/runcobo/runcobo/blob/main/CHANGELOG.md) before you upgrade.

It fits JSON APIs and server-rendered sites that live on PostgreSQL, MySQL or SQLite, written by people who like SQL and want errors early. It's a poor fit if you want an admin generator, an ORM or a large plugin ecosystem.

## What's included

| | |
| --- | --- |
| **Requests** | [Routing](/guide/routing), [typed input](/guide/contracts), [filters](/guide/filters), [uploads](/guide/uploads), [sessions and cookies](/guide/cookies) |
| **Responses** | [JSON, files, redirects](/guide/responses), [Jbuilder, Water and ECR templates](/guide/views), [event streams and WebSockets](/guide/realtime) |
| **Database** | [Typed methods from SQL](/guide/database), [migrations with checked rollbacks](/cli/database), [pagination](/guide/pagination) |
| **Around the app** | [OpenAPI and Swagger UI](/guide/openapi), [background jobs](/guide/jobs), [translations](/guide/i18n) |
| **In production** | [Errors](/guide/errors), [logs](/guide/logging), [rate limits and CORS](/guide/security), [TLS and graceful shutdown](/guide/server), [deploy scripts](/guide/deployment) |
| **Tools** | [`cobo`](/cli/), one command for the dev server, databases, tests, a console and deploys |

## Start here

<div class="card-grid">
<a class="card link" href="./quick-start">

**Quick Start** →

Build a small JSON API. No database needed.

</a>
<a class="card link" href="./example">

**Tutorial: A Blog** →

A complete application, one step at a time.

</a>
<a class="card link" href="../migrate/rails">

**Coming from Rails** →

What stays the same and what changes.

</a>
</div>
