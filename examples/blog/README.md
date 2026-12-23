# Blog: a complete Runcobo application

A small blog with posts and comments that uses every part of Runcobo:
routes, request contracts, filters, JSON and HTML views, a layout, pagination,
SQL migrations, generated queries and specs. The [tutorial in the
docs](https://runcobo.github.io/runcobo/guide/example) walks through it file by file.

It was created with `crystal init app blog` and `bin/cobo init`, so its layout
is the one every new Runcobo project starts with.

## Run it

You need Crystal 1.22, [sqlc](https://docs.sqlc.dev/en/latest/overview/install.html) 1.31.1
and PostgreSQL on 127.0.0.1:5432 with a `postgres` user.

```sh
cd examples/blog
shards install
bin/cobo test --prepare   # create blog_test, migrate, run the specs
bin/cobo dev              # create blog_development, migrate, seed, serve
```

Open http://localhost:3000 for the home page. The JSON API:

```sh
curl http://localhost:3000/posts
curl http://localhost:3000/posts/1

# Writing posts needs the admin token from BLOG_ADMIN_TOKEN.
export BLOG_ADMIN_TOKEN=secret   # set it before bin/cobo dev
curl -X POST http://localhost:3000/posts \
  -H 'Authorization: Bearer secret' -H 'Content-Type: application/json' \
  -d '{"title":"Hello","body":"My first post"}'

# Anyone can comment.
curl -X POST http://localhost:3000/posts/1/comments \
  -H 'Content-Type: application/json' -d '{"author":"Ada","body":"Nice post"}'
```

## Endpoints

| Method | Path | Action | Notes |
| --- | --- | --- | --- |
| `GET` | `/` | `Home::ShowHome` | HTML, with comment counts from one `JOIN` |
| `GET` | `/posts` | `Posts::ListPosts` | Paginated; comments loaded in one query per page |
| `GET` | `/posts/:id` | `Posts::ShowPost` | |
| `POST` | `/posts` | `Posts::CreatePost` | Admin token |
| `PATCH` | `/posts/:id` | `Posts::UpdatePost` | Admin token; omitted fields are kept |
| `DELETE` | `/posts/:id` | `Posts::DeletePost` | Admin token; deletes the comments too |
| `POST` | `/posts/:post_id/comments` | `Comments::CreateComment` | |

## Where things are

```text
db/migrations/              posts and comments tables
db/queries/                 named SQL queries; bin/cobo generate turns them into Crystal
src/actions/base_action.cr  Blog::BaseAction: the store, the bearer token check and a not_found helper
src/actions/posts.cr        the five post endpoints in one class
src/actions/posts/          their contracts and templates
src/actions/comments/       one endpoint, with its action in a file of its own
src/actions/home/           the HTML home page
src/actions/layouts/        the HTML layout
src/seed.cr                 sample data for development
spec/                       specs against the blog_test database
```

The generated `src/persistence/generated/queries.cr` is committed. Change a
migration or a query, then run `bin/cobo generate`; don't edit it by hand.
