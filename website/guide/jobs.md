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
    version: ~> 0.2.0
```

```sh
shards install
bin/cobo add queue
bin/cobo db migrate
```

`cobo add queue` copies the installed shard's migrations for the engine in `sqlc.yaml` into `db/migrations`, stamped with the current time, and writes `src/worker.cr` and `src/jobs/job.cr`. After updating the shard, run it again: it adds only the migrations the project lacks and never changes released ones.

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
end
```

Add other dependencies, such as a mailer, the same way. `Blog::Worker` is also where `around_perform`, `on_failed` and `on_shutdown` go.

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
