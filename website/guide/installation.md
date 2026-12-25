---
description: Install Crystal, add Runcobo to a project and set it up with PostgreSQL, MySQL, SQLite or no database.
---

# Installation

Four commands take you from an empty folder to a running app. If you'd rather learn by building something, start with the [Quick Start](/guide/quick-start).

## What you need

- [Crystal](https://crystal-lang.org/install/) 1.22.0 or newer, below 2.0. It comes with Shards, its package manager.
- For an app with a database, [sqlc](https://docs.sqlc.dev/en/latest/overview/install.html) 1.31.1, which turns your SQL into Crystal methods, and one of:
  - PostgreSQL or MySQL, running on your machine, with its command-line programs (`psql` and `pg_dump`, or `mysql` and `mysqldump`)
  - SQLite, with `sqlite3`. It needs no server.

## Create a project

Create a Crystal project, and add Runcobo to its `shard.yml`:

```sh
crystal init app blog
cd blog
```

```yaml [shard.yml]
dependencies:
  runcobo:
    github: runcobo/runcobo
    version: ~> 3.7
```

Install it, then choose your database:

::: code-group

```sh [PostgreSQL]
shards install
bin/cobo init
```

```sh [MySQL]
shards install
bin/cobo init --database mysql
```

```sh [SQLite]
shards install
bin/cobo init --database sqlite
```

```sh [No database]
shards install
bin/cobo init --database none
```

:::

`shards install` also builds `bin/cobo`, the [command-line tool](/cli/) you'll use for everything else. `cobo init` writes the [standard layout](/guide/project-structure), adds the database driver and generates the first query code. It never overwrites your files.

Start the app:

```sh
bin/cobo dev
```

```text
... INFO - runcobo: Runcobo 3.7.1 (development) is listening on http://localhost:3000
```

Open [http://localhost:3000](http://localhost:3000). Until you write a `get "/"` endpoint, you'll see this page, in development only:

<script setup>
import { onMounted, onUnmounted, ref } from 'vue'
import { withBase } from 'vitepress'

// Fit the frame to the page, which is taller on narrow screens; 64px is its body padding.
const frame = ref()
function fit() {
  const main = frame.value?.contentDocument?.querySelector('main')
  if (main) frame.value.style.height = `${Math.ceil(main.getBoundingClientRect().height) + 64}px`
}
// The frame may finish loading before the page hydrates and misses @load.
onMounted(() => {
  fit()
  window.addEventListener('resize', fit)
})
onUnmounted(() => window.removeEventListener('resize', fit))
</script>

<iframe ref="frame" class="welcome-preview" :src="withBase('/welcome-page.html')" title="The Runcobo welcome page" @load="fit"></iframe>

Next, write an endpoint in the [Quick Start](/guide/quick-start), or build a whole application in the [tutorial](/guide/example).

## If something goes wrong

### `cobo` can't connect to the database

It connects to `127.0.0.1` as `postgres` (PostgreSQL) or `root` (MySQL), without a password. Set `database_user` and `database_port` in [`runcobo.yml`](/cli/configuration#local-database) if yours differ. For a password, put a full URL in `DEVELOPMENT_DATABASE_URL` and `TEST_DATABASE_URL`.

`bin/cobo test --prepare` creates the test database and runs a spec that checks the connection.

### `cobo init` couldn't generate queries

sqlc is missing or isn't on your `PATH`. Install version 1.31.1, then run `bin/cobo generate`. The rest of the project is already set up.

### `bin/cobo` doesn't exist

Installing Runcobo runs one script, which compiles `cobo` from the installed source. If you passed `--skip-postinstall`, run `shards install` again without it. To skip the build on purpose, for example on a server that only needs the library, pass both `--skip-postinstall` and `--skip-executables`.

## Use `cobo` from anywhere

To run `cobo` instead of `bin/cobo`, install it from a checkout of the framework:

```sh
git clone https://github.com/runcobo/runcobo.git
cd runcobo
make install INSTALL_DIR="$HOME/.local/bin"   # installs cobo and runcobo-dbmate
```

`cobo` is a development and deployment tool. Your compiled application doesn't load it.
