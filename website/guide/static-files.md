---
description: Serve a directory of public files with caching, range requests and safe path handling.
---

# Static Files

Mount a directory with `Runcobo::StaticFiles`. It's an `HTTP::Handler`, so you add it to the server's handler list, in front of the router:

```crystal [src/main.cr]
require "./app"

Blog::Store.open(ENV["DATABASE_URL"], observer: Runcobo::QueryLog.observer(Blog::Store)) do |store|
  Runcobo.start(handlers: [
    Runcobo::LogHandler.new,
    Runcobo::ErrorHandler.new,
    Runcobo::StaticFiles.new("/assets", directory: "public", cache_control: "public, max-age=31536000, immutable"),
    Blog::RouteHandler.new(store),
    Runcobo::RouteNotFoundHandler.new,
  ] of HTTP::Handler)
end
```

This is the `main.cr` that `cobo init` writes, with one handler added. In a project without a database, the router is `Runcobo::RouteHandler.new` and there's no store to open.

Now `GET /assets/css/app.css` serves `public/css/app.css`.

| Argument | Description |
| --- | --- |
| `prefix` | URL path to mount at, starting with `/`. Use `"/"` to serve from the root. |
| `directory:` | The directory to serve, relative to the working directory or absolute |
| `cache_control:` | Optional `Cache-Control` value for successful file responses |

## Behavior

- Only `GET` and `HEAD` are allowed under the prefix; other methods get `405` with an `Allow: GET, HEAD` header.
- Requests outside the prefix, and files that don't exist, are passed to the next handler — so a missing asset ends in your normal `404`.
- Directory listings are disabled.
- `ETag`/`Last-Modified` conditional requests and `Range` requests are supported.
- Precompressed `.gz` siblings are served to clients that accept them.

## Safety

Paths are resolved strictly inside the directory. `..` segments, encoded traversal (`%2e%2e`), backslashes, NUL bytes, and symbolic links pointing outside the directory are all treated as "not found".

::: tip
Mounting at a dedicated prefix such as `/assets` keeps static files from shadowing your routes and makes long cache lifetimes safe. Fingerprint file names (e.g. `app.3f9a2c.css`) when you use `immutable`.
:::
