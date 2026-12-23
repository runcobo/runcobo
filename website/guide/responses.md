---
description: Send JSON, templates, text, files, redirects and empty responses from an action.
---

# Responses

An action ends by calling one of these:

| Call | Sends | Default status |
| --- | --- | --- |
| `render` | The action's [template](/guide/views) | 200 |
| `render_json(value)` | A value as JSON | 200 |
| `render_plain(text)` | Plain text | 200 |
| `render_body(body, content_type:)` | A string of any type | 200 |
| `render_file(path, content_type:)` | A file | 200 |
| `render_empty` | No body | 200 |
| `redirect(url)` | A redirect | 302 |

Each takes `status_code:`.

## JSON

For a small answer, pass a value:

```crystal
render_json({error: "conflict"}, status_code: 409)
```

Named tuples, hashes, arrays and any type that includes `JSON::Serializable` work. When the shape grows or is shared between endpoints, move it to a [Jbuilder template](/guide/views).

## Headers

Set them on `response` before you render. Once a body has been sent, it's too late:

```crystal
response.headers["Cache-Control"] = "private, max-age=60"
render_json({ok: true})
```

For cookies, see [Cookies & Sessions](/guide/cookies).

## Text and other types

```crystal
render_plain "pong"
render_body csv, content_type: "text/csv"
```

Without `content_type:`, `render_body` sets no `Content-Type`.

## Files

```crystal
render_file "storage/reports/2026-q3.pdf",
  content_type: "application/pdf",
  filename: "report.pdf"
```

The browser downloads it as `report.pdf`. Pass `disposition: "inline"` to show it in the browser instead.

The path is relative to the folder the app runs in. Never build it from user input without checking it. To serve a whole folder of public files, use [Static Files](/guide/static-files).

## Redirects

```crystal
redirect "/posts"                                # 302
redirect "/posts/#{post.id}", status_code: 303   # after a form is submitted
```

## Empty responses

```crystal
render_empty status_code: 204
```

### `HEAD` and conditional requests

Runcobo never removes a body because of the method or the status. You decide what to send, for example in an export that supports `HEAD` and `ETag`:

```crystal [src/actions/posts/export_post.cr]
require "digest/sha1"

class Posts::ExportPost < Posts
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
