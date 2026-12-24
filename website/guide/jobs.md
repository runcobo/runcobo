---
description: Run work after the response with Slate, a job queue in your own database — define, enqueue, retry, schedule and watch jobs.
---

# Background Jobs

Sending an email shouldn't make a visitor wait. Put it in a job, and a separate process, the **worker**, does it:

```crystal [src/jobs/notify_author_job.cr]
class Posts::NotifyAuthorJob < Blog::Job
  def perform(post_id : Int64, comment_id : Int64)
    post = store.get_post(id: post_id)
    # send the email
  end
end
```

```crystal
Posts::NotifyAuthorJob.enqueue(store, post_id: post.id, comment_id: comment.id)
```

Jobs come from [Slate](https://github.com/runcobo/slate), Runcobo's own job queue. It keeps them in tables in your PostgreSQL, MySQL 8 or SQLite database, so there's no Redis to run. The arguments are those of `perform`, checked when you compile.

## Set up

Add the shard, then let `cobo` do the rest:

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

Then load it in `src/app.cr`, after the generated queries:

```crystal [src/app.cr]
require "slate"
require "./jobs/**"
```

`cobo add queue` wrote:

| File | What it does |
| --- | --- |
| `db/migrations/` | Slate's tables |
| `src/jobs/job.cr` | `Blog::Job`, which gives your jobs `store`. Add other [dependencies](/guide/server#dependency-injection), such as a mailer, the same way |
| `src/worker.cr` | The worker process |
| `src/jobs/dashboard.cr` | The [dashboard](#dashboard), mounted in `src/main.cr` |

After you update the shard, run `cobo add queue` again. It adds only the migrations you don't have.

Run the worker next to `cobo dev`:

```sh
bin/cobo runner src/worker.cr
```

## Enqueue with your data

Inside a transaction, a job is stored only if the transaction commits. You never send an email about a comment that wasn't saved:

```crystal
store.transaction do |tx|
  comment = tx.create_comment(post_id: post.id, author: input.author, body: input.body)
  Posts::NotifyAuthorJob.enqueue(tx, post_id: post.id, comment_id: comment.id)
end
```

Later, or on another queue:

```crystal
Posts::NotifyAuthorJob.set(wait: 10.minutes, queue: :digests)
  .enqueue(store, post_id: post.id, comment_id: comment.id)
```

Many at once:

```crystal
Posts::NotifyAuthorJob.enqueue_all(store) do |bulk|
  comments.each { |comment| bulk.add(post_id: post.id, comment_id: comment.id) }
end
```

::: warning A job can run twice
If a worker crashes, its jobs run again. Make a second run harmless, for example by checking whether the email was already sent.
:::

## Retries and other settings

A job that raises runs again, up to 3 times by default, with a wait that starts at 15 seconds and doubles, up to an hour.

```crystal
class Posts::NotifyAuthorJob < Blog::Job
  queue :mail                   # default: default
  priority 0                    # lower runs first
  retry 5
  discard_on ArgumentError      # give up at once

  # ...
end
```

| Setting | For |
| --- | --- |
| `retry_on Error, attempts:, wait:` | Other rules for one kind of error |
| `unique` | One waiting job per set of arguments. `unique key: ->(user_id : Int64) { "user:#{user_id}" }` chooses the key |
| `job_name "Old::Name"` | Keep running jobs stored before you renamed the class |

In `perform` you also have `attempt`, `job_id`, `queue_name` and `enqueued_at`, and `retry_job(30.seconds, "reason")` runs the job again later.

To run code when a whole group is done, create a [batch](https://runcobo.github.io/slate/guide/batches). The [Slate documentation](https://runcobo.github.io/slate/) covers every other option.

## The worker

The `Slate.run` call in `src/worker.cr` decides how many jobs run at once and which queues come first. `cobo add queue` wrote a simple one, which you can extend:

```crystal [src/worker.cr]
Slate.run(store, worker: Blog::Worker.new(store), concurrency: 10,
  queues: [:critical, :default, :*], listen_url: ENV["DATABASE_URL"]) do |setup|
  setup.recurring "digest", Digests::SendJob, cron: "0 8 * * *", timezone: "Asia/Shanghai"
  setup.group "reports", concurrency: 1, queues: [:reports]
end
```

- **Queues** in a list are strict: the first goes first, and `:*` is every other queue. A hash such as `{critical: 6, default: 1}` shares by weight.
- **`recurring`** runs a job on a schedule, with `cron:` or `every: 10.minutes`. However many workers you run, each time is enqueued once.
- **A `group`** gives some queues their own limit.

`SLATE_CONCURRENCY`, `SLATE_QUEUES` and `SLATE_POLL_INTERVAL` override these from outside.

A job that computes for long without reading or writing anything should call `Fiber.yield` now and then, so others get a turn. There's no time limit per job; set timeouts on what it calls.

On a server, list the worker in [`deploy/config.sh`](/guide/deployment#workers). A small app can run jobs in the web process instead, with `Slate.runner(store, concurrency: 3, trap_signals: false)`, then `start` and `shutdown`.

## The request's ID and locale

A job remembers two things about the request that enqueued it:

- **Its ID,** so the job's log lines can be found with the request's.
- **Its language,** so an email goes out in the reader's.

`src/jobs/job.cr` does the second. Add a value of your own, such as a tenant, to `Slate.capture_context` there, and read it with `job.context["tenant_id"]?`.

## Dashboard

`/jobs` shows what's waiting, running and failing, with a live chart. You can search, retry, run now, discard or delete jobs, one or many.

It answers `403` until you set `SLATE_WEB_USER` and `SLATE_WEB_PASSWORD`. Serve it over HTTPS, because the browser sends the password with each request.

To use your app's own sign-in, pass a block in `src/jobs/dashboard.cr`:

```crystal
Slate::Web.new(store, path: "/jobs") { |context| admin?(context) }
```

From a terminal, once the worker is built:

```sh
bin/worker status                  # queues, workers and recurring jobs
bin/worker failed --limit 50       # what failed, and why
bin/worker retry 42 43             # run them again
bin/worker discard 42              # give up on one
bin/worker prune --older-than 7d   # delete old finished jobs
```

## Test jobs

`require "slate/testing"` in `spec/spec_helper.cr` gives you `Slate::Testing.capture`, to check what was enqueued, and `Slate::Testing.perform_enqueued`, to run it.
