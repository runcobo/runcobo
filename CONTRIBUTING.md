# Contributing to Runcobo

Thanks for helping. Bug reports, documentation fixes and pull requests are all welcome.

## Set up

You need Crystal >= 1.22.0 and < 2.0.0, Shards and Make. Then:

```shell
git clone https://github.com/runcobo/runcobo.git
cd runcobo
make check
```

`make check` installs the dependencies, builds the framework and its query generator, runs the
specs, compiles the example applications, checks formatting and builds `bin/cobo`. It installs
nothing into system directories. Pull requests run the same command, without repository secrets, so
one from a fork gets the full checks.

Two checks need more:

- `make generate-check` needs [sqlc](https://docs.sqlc.dev/en/latest/overview/install.html) 1.31.1.
- `make integration` runs the blog's specs against PostgreSQL on `127.0.0.1`, as the `postgres` user.

Checks on GitHub run on Crystal 1.22.0, 1.22.3 and the latest release.

## Everyday commands

```shell
make build          # Build bin/cobo; also the default for make
make test           # Install dependencies and run the specs
make examples-check # Compile the example applications without linking
make generate       # Regenerate the blog's queries (needs sqlc)
make generate-check # Check that the committed queries are up to date
make integration    # Run the blog's specs against PostgreSQL
make format         # Format the framework and the blog
make format-check   # Check formatting without changing files
make help           # List these commands
```

`shard.lock` is ignored here because Runcobo is a library. Applications should commit theirs.

### Work on a dependency at the same time

To use local clones of request-validation or crsql, create `shard.override.yml` in the Runcobo root.
Git ignores it:

```yaml
dependencies:
  request_validation:
    path: ../request-validation
  crsql:
    path: ../sqlc-gen-crystal
```

### Install `cobo` on your machine

`make install` puts `cobo` and dbmate in `/usr/local/bin`. Choose another folder with `INSTALL_DIR`,
and add it to your `PATH`:

```shell
make install INSTALL_DIR="$HOME/.local/bin"
```

## The manual

The site's source is in [`website/`](website), built with VitePress:

```shell
cd website
npm install
npm run docs:dev
```

Check examples against [`examples/blog`](examples/blog), which is compiled and tested.

## Send a change

1. [Fork the repository](https://github.com/runcobo/runcobo/fork) and create a branch.
2. Write specs, and run `make check`. `make format` fixes formatting.
3. Open a pull request against `main`.
