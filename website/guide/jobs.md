---
description: Run work in the background with the Slate shard, a job queue stored in your own database.
---

# Background Jobs

Background jobs come from the [Slate](https://github.com/runcobo/slate) shard: a job queue in your application's own PostgreSQL, MySQL 8 or SQLite database. There is no Redis to run, and a job enqueued inside a transaction is stored only if the transaction commits. The shard runs its own SQL, so nothing is generated in your project, and it works in any Crystal application.

## Set up

Add the shard, install it and let `cobo` copy its migrations:

```yaml [shard.yml]
dependencies:
  slate:
    github: runcobo/slate
    version: ~> 0.4.0
```

```sh
shards install
bin/cobo add queue
bin/cobo db migrate
```

`cobo add queue` copies the installed shard's migrations for the engine in `sqlc.yaml` into `db/migrations`, stamped with the current UTC time, writes `src/worker.cr`, `src/jobs/job.cr` and `src/jobs/dashboard.cr`, and mounts the [dashboard](#dashboard) in `src/main.cr`. After updating the shard, run it again: it adds only the migrations the project lacks and never changes released ones.

Then load the shard and the jobs in `src/app.cr`, after the generated queries:

```crystal [src/app.cr]
require "runcobo"
require "pg"
require "./persistence/generated/queries"
require "slate"
require "./jobs/**"
```

`src/jobs/job.cr` gives jobs the store the way the `RouteHandler` gives it to actions: `Blog::Job` holds it, and `Blog::Worker#build_job`, which `src/worker.cr` passes to Slate, sets it before each job runs.

```crystal [src/jobs/job.cr]
Slate.capture_context { |context| context["locale"] = I18n.locale }

abstract class Blog::Job < Slate::Job
  getter! store : Blog::Store::Queries

  def inject(@store : Blog::Store::Queries) : self
    self
  end
end

class Blog::Worker < Slate::Worker
  def initialize(@store : Blog::Store::Queries)
  end

  def build_job(job : Slate::Job) : Slate::Job
    job.is_a?(Blog::Job) ? job.inject(@store) : job
  end

  def around_perform(job : Slate::Job, & : -> Nil) : Nil
    I18n.with_locale(job.context["locale"]? || I18n.default_locale) { yield }
  end
end
```

Add other dependencies, such as a mailer, the same way. `Blog::Worker` is also where `on_failed` and `on_shutdown` go.

### The request's ID and locale

A job runs later, in the worker, so it would start with no request ID in its logs and in the default locale. Slate stores a small context with each job instead:

- **The request ID** in the log context at enqueue is set again while the job runs, so the job's log lines carry the ID of the request that enqueued it. Slate does this by itself.
- **The locale** is captured by `Slate.capture_context` and restored by `around_perform` above, so an email the job sends uses the reader's language.

Add other values, such as a tenant ID, to the same block, and read them with `job.context["tenant_id"]?`.

## Use it

```crystal
class Posts::NotifyAuthorJob < Blog::Job
  queue :mail

  def perform(post_id : Int64, comment_id : Int64)
    post = store.get_post(id: post_id)
  end
end

queries.transaction do |tx|
  comment = tx.create_comment(post_id: post.id, body: input.body)
  Posts::NotifyAuthorJob.enqueue(tx, post_id: post.id, comment_id: comment.id)
end
```

Jobs take the generated `Queries`, a `DB::Database`, a connection or a transaction. Retries, unique jobs, batches, recurring jobs, worker settings and testing are described in the [shard's README](https://github.com/runcobo/slate#readme).

## Run workers

Run the worker locally with `bin/cobo runner src/worker.cr`; on a server, list it in `WORKERS` in `deploy/config.sh` (see [Deployment](/guide/deployment#workers)). With a command it looks at the queue instead:

```sh
bin/worker status                  # jobs per queue and state, worker processes, recurring jobs
bin/worker failed --limit 50       # latest failed and discarded jobs with their errors
bin/worker retry 42 43             # run failed jobs again from their first attempt (or --all)
bin/worker prune --older-than 7d   # delete ended jobs and batches older than 7 days
```

## Dashboard

`cobo add queue` also sets up Slate's web dashboard at `/jobs`: counts per state, a live chart, the last seven days, queues and their latency, worker processes, and lists of retries, scheduled, dead and recurring jobs and batches. Lists can be searched, and failed or scheduled jobs retried, run now, discarded or deleted, one at a time or several at once.

`src/jobs/dashboard.cr` builds it, and `src/main.cr` lists it before the route handler:

```crystal [src/jobs/dashboard.cr]
require "slate/web"

module Blog::JobsDashboard
  def self.handler(store : Blog::Store::Queries) : Slate::Web
    Slate::Web.new(store, path: "/jobs",
      username: ENV["SLATE_WEB_USER"]?, password: ENV["SLATE_WEB_PASSWORD"]?)
  end
end
```

```crystal [src/main.cr]
Runcobo.start(handlers: [
  Runcobo::LogHandler.new,
  Runcobo::ErrorHandler.new,
  Blog::JobsDashboard.handler(store),
  Blog::RouteHandler.new(store),
  Runcobo::RouteNotFoundHandler.new,
] of HTTP::Handler)
```

If `src/main.cr` no longer looks the way `cobo init` wrote it, `cobo add queue` leaves it alone and prints the line to add.

The dashboard is closed until you set both `SLATE_WEB_USER` and `SLATE_WEB_PASSWORD`: until then every page answers `403`. They ask for HTTP Basic sign-in, so serve the app over HTTPS, and on a server put them in `shared/production.env`. To use the app's own sign-in instead, pass a block that says whether to let the request in:

```crystal
Slate::Web.new(store, path: "/jobs") { |context| admin?(context) }
```

`location:` sets the time zone of the times shown and `refresh:` how often the dashboard updates; see the [shard's README](https://github.com/runcobo/slate#dashboard).
