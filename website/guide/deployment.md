---
description: Build a release binary, configure it with environment variables, migrate the database, and run Runcobo in production.
---

# Deployment

A Runcobo app compiles to a single executable with its templates and generated queries inside. Deploying means building that executable, migrating the database, and running it with the right environment.

There are two routes:

- **[Deploy with `cobo add deploy`](#deploy-with-cobo-add-deploy)** — shell scripts that do every step on a server you control.
- **[Deploy another way](#deploy-another-way)** — the same steps one by one, for other platforms or your own tooling.

## Deploy with `cobo add deploy`

```sh
bin/cobo add deploy            # binaries under systemd
bin/cobo add deploy --docker   # or docker containers
```

This writes plain shell scripts into `deploy/`. They're yours from then on: read them, change them, and keep them in version control.

| File | What it's for |
| --- | --- |
| `config.sh` | Server, directory, web ports, workers and other settings |
| `setup.sh` | Prepares the server once |
| `deploy.sh` | Builds, uploads, migrates and restarts |
| `rollback.sh` | Returns to an earlier release |
| `server.sh` | Runs on the server; the other scripts call it, and you can too |
| `nginx.conf` | The nginx site, balancing between the web processes |
| `APP@.service`, `APP-worker@.service` | systemd services (binary mode) |
| `Dockerfile` | The image (docker mode) — see [In a container](#in-a-container) |

### How it runs

```text
nginx :80 ──┬── web :3001
            └── web :3002        worker (one per entry in WORKERS)
```

On the server, everything lives under `APP_DIR` (default `/opt/APP`), laid out as with Capistrano:

```text
/opt/blog
├── current -> releases/20261210093812
├── releases/                    the last KEEP_RELEASES releases
├── shared/
│   ├── production.env           runtime configuration (KEY=value, mode 0600)
│   └── public/uploads/          SHARED_DIRS, kept across releases
└── deploy/                      config.sh and server.sh from your last deploy
```

`deploy/deploy.sh` then:

1. Builds the web process, each worker and, when the project has `sqlc.yaml`, `cobo`. In binary mode Crystal cross-compiles them for `TARGET` and the server links them; in docker mode `docker build` makes an image for `PLATFORM`.
2. Uploads the release over ssh, with `runcobo.yml`, `sqlc.yaml`, `db/migrations/`, `public/`, `config/openapi/` and `swagger/` when the project has them. Images are streamed with `docker save` and `docker load`, so no registry is involved.
3. Runs `cobo db migrate production` with the new release. If it fails, the release is deleted and the running one keeps serving.
4. Points `current` at the new release and restarts one process at a time, waiting for each web process to answer `HEALTH_PATH`. While one restarts, nginx retries its requests on the other.
5. If a web process doesn't come up, switches back to the previous release, restarts it and deletes the failed one.
6. Deletes releases beyond `KEEP_RELEASES`, and their images.

`deploy/rollback.sh` points `current` at the previous release (or the one you name) and restarts the same way; `deploy/rollback.sh --list` shows the releases. Neither rolls the database back, so write migrations the [running version can live with](#_3-migrate-the-database).

### Workers

Background processes, such as a job worker or a scheduler, are separate entry files listed in `deploy/config.sh`:

```sh
WORKERS=(worker:src/worker.cr)
```

Each builds into `bin/NAME` and runs as `APP-worker@NAME` (or the container `APP-NAME`), with the same `shared/production.env` as the web processes. They aren't exposed through nginx. On each deploy they get `SIGTERM` and up to 60 seconds (35 in docker) to finish what they're doing. The [job queue](/guide/jobs) worker waits 30 seconds by default and then puts unfinished jobs back, inside both limits.

### First deploy

1. Set `SERVER` in `deploy/config.sh` and your domain in `deploy/nginx.conf`.
2. Run `deploy/setup.sh`. It asks for the sudo password on the server if needed, creates `APP_DIR`, installs the systemd services (letting the deploy user restart only those) or checks docker, and installs and reloads the nginx site.
3. Fill in `shared/production.env` on the server, for example `DATABASE_URL=...`. Every process reads it, and so do migrations: `cobo db migrate production` reads `PRODUCTION_DATABASE_URL`, and `server.sh` sets it to `DATABASE_URL` unless the file sets it.
4. Run `deploy/deploy.sh`.

nginx passes the client address in `X-Forwarded-For` and `X-Real-IP`; trust `127.0.0.1` as a proxy so `request.remote_ip` sees it — see [Behind a load balancer](#behind-a-load-balancer).

The server needs nginx, curl and flock. Binary mode also needs systemd, a C compiler and the libraries the link step names — on Debian and Ubuntu, `apt install build-essential libgc-dev libpcre2-dev libssl-dev zlib1g-dev libyaml-dev libxml2-dev libgmp-dev`. `setup.sh` fetches dbmate on your machine and uploads it, so the server doesn't need to reach GitHub. Docker mode needs docker on both machines.

Run `server.sh` on the server to restart or inspect without deploying:

```sh
/opt/blog/deploy/server.sh releases
/opt/blog/deploy/server.sh restart
/opt/blog/deploy/server.sh rollback
```

## Deploy another way

### 1. Build a release binary

```sh
shards install --production
crystal build src/main.cr --release --no-debug -o bin/server
```

`--release` turns on optimizations; build on the same OS and CPU architecture you deploy to. `shards install` also builds `bin/cobo`, which the [migration step](#_3-migrate-the-database) uses.

What the application process needs at runtime:

| Ship | Why |
| --- | --- |
| `bin/server` | The application — templates, layouts and generated queries are inside it |
| `public/` | Only if you serve [static files](/guide/static-files) from it |
| `config/openapi/`, `swagger/` | Only if you use [OpenAPI](/guide/openapi): Swagger UI at `/docs` reads them |
| Any directory you read or write at runtime | e.g. the target of [`render_file`](/guide/responses#files) or saved [uploads](/guide/uploads) |

It doesn't need `src/` (templates included), `lib/`, `db/queries/`, sqlc or `cobo`. The [migration step](#_3-migrate-the-database) is different: it runs `cobo` and needs a few project files.

#### In a container

Run `bin/cobo add deploy --docker` and use the `deploy/Dockerfile` it writes, whether or not you use the other scripts. It:

- builds in the Alpine-based `crystallang/crystal` image and links every binary statically: the web process (the `WEB_MAIN` build argument, default `src/main.cr`), each worker in the `WORKERS` build argument and, when the project has `sqlc.yaml`, `cobo`;
- adds a checksum-verified dbmate, `runcobo.yml`, `sqlc.yaml` and `db/migrations/`, so the image can run its own migrations, and `public/`, `config/openapi/` and `swagger/`;
- ends in plain `alpine` with CA certificates and `tzdata`, runs as an unprivileged user (UID 10001), and starts `/app/bin/web`.

`deploy.sh` builds it from a clean copy of `shard.yml`, `shard.lock`, `src/`, `runcobo.yml`, `sqlc.yaml`, `db/migrations/`, `public/`, `config/openapi/` and `swagger/`. Give your own build the same files as its context, not the whole project directory, so a local `lib/` isn't copied over the one installed in the image.

### 2. Configure with environment variables

Runcobo reads these at startup:

| Variable | Default | Description |
| --- | --- | --- |
| `HOST` | `0.0.0.0` | Address to listen on |
| `PORT` | `3000` | Port to listen on |
| `REUSE_PORT` | `false` | `true` lets several processes share the port ([details](/guide/server#multiple-processes)). Any other value fails at startup. |
| `CERT`, `KEY` | — | Certificate chain and private key files to serve HTTPS directly. Set both or neither. |
| `RUNCOBO_ENV` | `development` | The application's environment, read by `Runcobo.env` ([details](/guide/server#environment)). Set `production` in production and `staging` on a staging server. The `cobo add deploy` scripts set `production`. |
| `SKIP_LOG` | — | `true` leaves the access log and request IDs out of the default handlers ([details](/guide/logging#turning-access-logs-off)). It does nothing when you pass your own `handlers:`, as the blog does. |

Your own code reads the rest. In the blog app, `main.cr` reads `DATABASE_URL`. If you call [`Log.setup_from_env`](/guide/logging#configuring-output), `LOG_LEVEL` sets the log level.

Arguments passed to `Runcobo.start` in code take precedence over these variables.

### 3. Migrate the database

Run migrations from your deploy job, before starting the new version. Unlike the application, this step needs the toolchain: the `cobo` binary, `runcobo.yml`, `sqlc.yaml` (the engine comes from it) and `db/migrations/` from the release being deployed, and dbmate, which `cobo` runs. `cobo` uses a dbmate on the `PATH`, or downloads a pinned copy into `.local/` the first time.

```sh
export PRODUCTION_DATABASE_URL="postgresql://app@db.internal:5432/blog"
bin/cobo db status production --exit-code    # optional: fail if anything is pending
bin/cobo db migrate production --wait --migration-lock-timeout 2m
```

`cobo` ignores `DATABASE_URL`: production commands read only `PRODUCTION_DATABASE_URL`.

- PostgreSQL URLs get **`sslmode=verify-full`** unless they set another `sslmode`.
- On PostgreSQL, an advisory lock stops two deploys from migrating at once. MySQL and SQLite have no migration lock, so run one deploy at a time; MySQL URLs get `tls=true` unless they set `tls`.
- `bin/cobo db rollback production` rolls back the most recent migration. Check that the running version doesn't need what it undoes.

`cobo task run NAME`, `cobo runner FILE`, `cobo console`, `cobo db seed` and `cobo db console` take `production` (or `staging`) the same way, to run against that database from a machine with Crystal and access to it — see the [CLI](/cli/#cobo-task).

Write migrations that the **running** version can live with — add columns before code uses them, drop them after it stops. See [Migrations](/cli/database#staging-and-production) for all options.

### 4. Run the server

```sh
RUNCOBO_ENV=production DATABASE_URL="postgresql://app@db.internal:5432/blog" PORT=8080 ./bin/server
```

## Running in production

These apply whichever route you took.

### Health checks

Point your load balancer or orchestrator at `GET /healthcheck`. It returns `200` with the current time and doesn't touch the database.

### Stopping and restarting

On `SIGTERM` (or `SIGINT`), Runcobo stops accepting connections, answers new requests on open connections with `503`, and waits up to **30 seconds** for in-flight requests before exiting. Give your orchestrator a longer grace period — Kubernetes' default `terminationGracePeriodSeconds` is 30, for example, so set it to 35 or more. Change the wait with [`shutdown_timeout:`](/guide/server#graceful-shutdown).

### Behind a load balancer

If TLS terminates at a proxy, configure [trusted proxies](/guide/proxies) so `request.remote_ip`, `request.scheme` and `request.base_url` reflect the client, not the proxy:

```crystal
Runcobo.start(
  handlers: handlers,
  proxy_config: Runcobo::ProxyConfig.new(trusted_proxies: ["10.0.0.0/8"]),
)
```

Event streams and WebSockets also need a long read timeout and, for WebSockets, the upgrade headers — see [Behind a proxy](/guide/realtime#behind-a-proxy).

### Logs

Logs go to standard output, one line per request with its request ID ([details](/guide/logging)). Let your platform collect stdout, and forward `X-Request-Id` from your load balancer to correlate its logs with yours.

## Checklist

- Built with `--release` for the target platform
- `RUNCOBO_ENV=production` set (it defaults to `development`); the startup log shows `(production)`
- `public/` and any runtime directories shipped
- `DATABASE_URL` and other secrets kept out of the repository: in the environment, or in a file only the server can read, such as `shared/production.env`
- Migrations applied by the deploy job before the new version starts
- Health check on `/healthcheck`
- Shutdown grace period longer than `shutdown_timeout`
- Trusted proxies configured if TLS ends at a load balancer
