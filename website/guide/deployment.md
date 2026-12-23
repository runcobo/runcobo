---
description: Put a Runcobo app on a server with cobo add deploy, or build, migrate and run it your own way.
---

# Deployment

A Runcobo app is one executable, with its templates and queries inside. To deploy it you build that file, migrate the database and start it.

If you have a Linux server, `cobo` writes scripts that do all of it. For anything else, [the steps are below](#deploy-another-way).

## Deploy to your own server

```sh
bin/cobo add deploy            # runs the executable with systemd
bin/cobo add deploy --docker   # or in containers
```

This writes shell scripts to `deploy/`. They're yours: read them, change them and commit them.

### The first time

1. Put your server's address in `SERVER` in `deploy/config.sh`, and your domain in `deploy/nginx.conf`.
2. Run `deploy/setup.sh`. It prepares the server: folders, services and the nginx site.
3. On the server, fill in `/opt/blog/shared/production.env`, one `KEY=value` per line. `DATABASE_URL` is the one you surely need.
4. Run `deploy/deploy.sh`.

nginx passes the visitor's address along. [Trust `127.0.0.1`](/guide/proxies) so your app sees it.

::: details What the server needs
nginx, curl and flock.

With systemd, also a C compiler and the libraries the app links to. On Debian and Ubuntu: `apt install build-essential libgc-dev libpcre2-dev libssl-dev zlib1g-dev libyaml-dev libxml2-dev libgmp-dev`.

With containers, docker on both machines. No registry is involved: images go over ssh.
:::

### Every time after that

```sh
deploy/deploy.sh               # build, upload, migrate, restart
deploy/rollback.sh             # back to the previous release
deploy/rollback.sh --list
```

A deploy doesn't interrupt visitors. There are two web processes behind nginx, and they restart one at a time:

1. Build the web process, the workers and `cobo`, and upload them.
2. Migrate the database. If that fails, the new release is deleted and the old one keeps running.
3. Restart each process, and wait until it answers `/healthcheck`. If one doesn't, go back to the old release.
4. Delete old releases, except the last five.

A rollback doesn't touch the database, so write [migrations the old version can live with](#migrations-and-the-running-version).

### What's on the server

```text
/opt/blog
├── current -> releases/20261210093812
├── releases/                    the last KEEP_RELEASES releases
├── shared/
│   ├── production.env           settings and secrets
│   └── public/uploads/          SHARED_DIRS, kept between releases
└── deploy/                      server.sh and config.sh
```

If your app saves uploads, list their folder in `SHARED_DIRS`, or the next release won't have them.

To restart or look around on the server itself:

```sh
/opt/blog/deploy/server.sh restart
/opt/blog/deploy/server.sh releases
/opt/blog/deploy/server.sh rollback
```

### Workers

List other processes, such as the [job worker](/guide/jobs), in `deploy/config.sh`:

```sh
WORKERS=(worker:src/worker.cr)
```

Each is built from its entry file and runs with the same settings as the web processes. On a deploy it gets up to 60 seconds to finish what it's doing, or 35 in docker. The job worker waits 30 by default, then puts unfinished jobs back.

## Deploy another way

### 1. Build

```sh
shards install --production
crystal build src/main.cr --release --no-debug -o bin/server
```

Build on the same operating system and kind of processor you'll run it on. For a container, use the `deploy/Dockerfile` that `bin/cobo add deploy --docker` writes, even if you don't use the scripts. It links everything statically into a small Alpine image that runs as an unprivileged user.

Ship the executable, and next to it only what your app reads while it runs:

- `public/`, if you serve [static files](/guide/static-files)
- `config/openapi/` and `swagger/`, if you use [OpenAPI](/guide/openapi)

It doesn't need the source, the templates, sqlc or `cobo`.

### 2. Migrate

Before you start the new version:

```sh
export PRODUCTION_DATABASE_URL="postgresql://app@db.internal:5432/blog"
bin/cobo db migrate production --wait --migration-lock-timeout 2m
```

This step does need `cobo`, with `runcobo.yml`, `sqlc.yaml` and `db/migrations/` from the release you're deploying. It ignores `DATABASE_URL`, so a stray variable can't point it at the wrong database. [Options and TLS](/cli/database#staging-and-production).

### 3. Run

```sh
RUNCOBO_ENV=production DATABASE_URL="postgresql://app@db.internal:5432/blog" PORT=8080 ./bin/server
```

| Variable | Default | |
| --- | --- | --- |
| `RUNCOBO_ENV` | `development` | **Set it to `production`** |
| `HOST`, `PORT` | `0.0.0.0`, `3000` | Where to listen |
| `REUSE_PORT` | `false` | `true` lets several processes share the port, one per CPU core |
| `CERT`, `KEY` | | Files for HTTPS, if no proxy does it |
| `SESSION_SECRET` | | Needed for [sessions](/guide/cookies#secrets) |

`DATABASE_URL` and any others are read by your own code.

## In production

### Health checks

Point your load balancer at `GET /healthcheck`. It answers without touching the database.

### Stopping

On `SIGTERM` the app finishes the requests it has, for [up to 30 seconds](/guide/server#shutting-down). Give it a little longer before you kill it. Kubernetes waits 30 seconds by default, so raise `terminationGracePeriodSeconds` to 35.

### Behind a load balancer

[List it as a trusted proxy](/guide/proxies), or every visitor seems to have its address. Event streams and WebSockets also need [a long timeout](/guide/realtime#behind-nginx).

### Logs

They go to standard output, one line per request with its ID. Have your load balancer send `X-Request-Id`, and you can match its logs with yours.

### Migrations and the running version

For a moment, the old version runs on the new database. Add a column before the code that uses it, and drop one only after nothing uses it.

### Consoles and tasks

From a machine with Crystal and access to the database, `bin/cobo console production`, `bin/cobo task run NAME production` and `bin/cobo runner FILE production` work on production data, through `PRODUCTION_DATABASE_URL`.

## Before you go live

- [ ] Built with `--release`, for the right platform
- [ ] The startup log says `(production)`
- [ ] Secrets are in the environment or in a file only the server can read, not in the repository
- [ ] Migrations run before the new version starts
- [ ] The load balancer checks `/healthcheck`, and is a trusted proxy
- [ ] The [security checklist](/guide/security#before-you-go-live)
