---
description: Short answers about Runcobo — fit, databases, production, requests and development.
---

# FAQ

## Choosing Runcobo

### Do I need to know Crystal?

It helps to know Ruby, whose syntax Crystal borrows. The [Quick Start](/guide/quick-start) is readable without either. For the language itself, see the [Crystal book](https://crystal-lang.org/reference/).

### Is there an ORM?

No. You write SQL, and call it as typed methods. [Database Access](/guide/database) shows how that feels, and [this list](/guide/query-recipes#what-sql-first-costs) what it costs.

### Can I use it without a database?

Yes: `bin/cobo init --database none`. The [Quick Start](/guide/quick-start) does.

### Which databases work?

PostgreSQL, MySQL and SQLite.

### Can it render HTML, or only JSON?

Both. [Water and ECR](/guide/views) write HTML, with layouts and partials.

### Does it have sign-in built in?

It has the parts, not the pages: an encrypted [session](/guide/cookies#session), [filters](/guide/filters) to protect actions, and [signed links](/guide/cookies#links-that-can-t-be-forged) for password resets. Crystal's `Crypto::Bcrypt::Password` hashes passwords. You write the sign-in action.

## Requests

### Does a `GET` request accept a JSON body?

Yes. `validate` reads the body of every request, whatever the method.

HTTP allows it but gives it no meaning, so some proxies and clients drop it, and a browser's `fetch` refuses to send it. Use it between services you control. For a public API, use the query string, with a repeated key for a list (`?tag=a&tag=b`), or a `POST /posts/search`.

### What if the path, query and body have a field with the same name?

[The path wins, then a JSON body, then the query.](/guide/contracts#one-contract-the-whole-request)

### How do I tell "not sent" from `null`?

With [`input.<field>_present?`](/guide/contracts#not-sent-or-null).

### How large can a request be?

1 MiB, unless you [change it](/guide/uploads#change-the-size-limit).

## Development

### Why does `cobo dev` take a moment after I save?

It compiles your app. The old version keeps answering until the new one is ready. Development builds skip the optimizations of `--release`, which take much longer.

### Where does the "You're on Runcobo!" page come from?

`GET /` shows it in development until you write an action for that address. If you see it in production, `RUNCOBO_ENV` isn't set to `production`.

### How do I find the code behind a URL?

Run `bin/cobo routes`.

### Where is the reference for every class and method?

In the [API Reference](https://runcobo.github.io/runcobo/api/).

## Production

### What do I need on the server?

The compiled app, and `public/` if you serve files from it. No Crystal, no sqlc and no source code. The step that migrates the database also needs `cobo` and your migrations. [Deployment](/guide/deployment) has scripts for both.

### How do I use more than one CPU core?

Run [one process per core](/guide/server#options), with `REUSE_PORT=true`.

### Do rate limits and circuit breakers work across processes?

No. Each process counts for itself. For one limit across all of them, set it at your proxy.

## Something else?

[Open an issue](https://github.com/runcobo/runcobo/issues) on GitHub.
