---
description: Send JSON, text, raw bodies, files, redirects and empty responses from an action.
---

# Responses

An action responds by calling one render method — usually as its last expression.

## JSON

```crystal
render_json({id: post.id, title: post.title})
render_json(posts.map { |post| {id: post.id, title: post.title} })
render_json({error: "conflict"}, status_code: 409)
```

Anything with a `to_json` method works: named tuples, hashes, arrays, and your own types that `include JSON::Serializable`. The `Content-Type` is `application/json`.

For larger or reused JSON shapes, use a [Jbuilder template](/guide/views) instead.

## Plain text

```crystal
render_plain "pong"
render_plain "Not here", status_code: 404
```

Sets `Content-Type: text/plain`.

## A body with any content type

```crystal
render_body csv_string, content_type: "text/csv"
render_body "<h1>Hello</h1>", content_type: "text/html", status_code: 200
```

`content_type:` is optional; without it, no `Content-Type` header is set.

## Files

```crystal
render_file "storage/reports/2026-q3.pdf",
  content_type: "application/pdf",
  filename: "report.pdf"              # suggested download name
```

| Option | Default | Description |
| --- | --- | --- |
| `content_type:` | *required* | The file's MIME type |
| `filename:` | `nil` | Download name in `Content-Disposition` |
| `disposition:` | `"attachment"` | Use `"inline"` to display in the browser |
| `status_code:` | `200` | |

The path is resolved relative to the working directory. Never pass a path built from user input without checking it. To serve a whole directory of public assets, use [Static Files](/guide/static-files) instead.

## Redirects

```crystal
redirect "/posts"                              # 302 Found
redirect "/posts/#{post.id}", status_code: 303 # See Other, after a POST
redirect "https://example.com", status_code: 301
```

## Empty responses

`render_empty` sends no body. Use it for `204 No Content`, `304 Not Modified` and `HEAD` responses:

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  delete "/posts/:id", :delete_post, before: authenticate do
    input = validate(DeletePostContract)
    if store.delete_post(id: input.id) > 0
      render_empty status_code: 204
    else
      not_found "post"
    end
  end
end
```

`store.delete_post` returns the number of deleted rows.

Runcobo never strips a body for you based on the method or status code — you decide. An action that answers both `GET` and `HEAD`, written [as a class](/guide/actions#an-action-as-a-class) because it has two routes:

```crystal
require "digest/sha1"

class Posts::ExportPost < Blog::BaseAction
  get "/posts/:id/export"
  head "/posts/:id/export"

  call do
    input = validate(ExportPostContract)
    if post = store.get_post?(id: input.id)
      body = "#{post.title}\n"
      etag = %("#{Digest::SHA1.hexdigest(body)}")
      response.headers["ETag"] = etag
      if request.method == "HEAD"
        response.content_length = body.bytesize
        render_empty content_type: "text/plain"
      elsif request.headers["If-None-Match"]? == etag
        render_empty status_code: 304
      else
        render_body body, content_type: "text/plain"
      end
    else
      render_empty status_code: 404
    end
  end
end
```

## Templates

`render` renders a Jbuilder, Water or ECR template chosen by naming convention. See [Views](/guide/views).

## Headers, cookies and status

Use `response`, the action's `context.response`, for anything the render methods don't cover. Set headers **before** rendering — once the body starts, headers are sent:

```crystal
post "/theme", :set_dark_theme do
  response.headers["Cache-Control"] = "private, max-age=60"
  cookies.set :theme, "dark"
  render_json({ok: true})
end
```

See [Cookies & Sessions](/guide/cookies) for `cookies` and `session`.

## Summary

| Method | Content-Type | Default status |
| --- | --- | --- |
| `render_json(value)` | `application/json` | 200 |
| `render_plain(text)` | `text/plain` | 200 |
| `render_body(body, content_type: nil)` | as given | 200 |
| `render_file(path, content_type:)` | as given | 200 |
| `render_empty(content_type: nil)` | as given | 200 |
| `redirect(url)` | — | 302 |
| `render` | from the template engine | 200 |

All of them accept `status_code:`.
