---
description: Serve images, styles and scripts from a folder, with caching and safe paths.
---

# Static Files

Add `Runcobo::StaticFiles` to the handlers in `src/main.cr`, before the route handler:

```crystal [src/main.cr]
Runcobo.start(handlers: [
  Runcobo::LogHandler.new,
  Runcobo::ErrorHandler.new,
  Runcobo::StaticFiles.new("/assets", directory: "public"),
  Blog::RouteHandler.new(store),
  Runcobo::RouteNotFoundHandler.new,
] of HTTP::Handler)
```

`GET /assets/css/app.css` now serves `public/css/app.css`. A file that doesn't exist goes on to the next handler, and ends in your usual `404`.

The first argument is the address to serve under.

::: warning Serving from `/`
To serve files from the root, as in `/robots.txt`, put a `StaticFiles.new("/", directory: "public")` **after** the route handler. Before it, it covers every address, and refuses your app's `POST`, `PATCH` and `DELETE` requests with a `405`.
:::

## Cache them

Browsers can keep a file for good if its name changes with its content, as in `app.3f9a2c.css`:

```crystal
Runcobo::StaticFiles.new("/assets", directory: "public",
  cache_control: "public, max-age=31536000, immutable")
```

Without `cache_control:`, browsers can still ask whether a file has changed (`ETag` and `Last-Modified`).

## What it does

- Answers `GET` and `HEAD`, and refuses other methods with a `405`.
- Supports `Range` requests, for video and resumed downloads.
- Sends `app.css.gz` instead of `app.css` to browsers that accept it, if you put one next to it.
- Never lists a folder.
- Never leaves the folder: `..`, its encoded forms, and links that point outside are "not found".
