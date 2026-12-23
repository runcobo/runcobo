---
description: Accept multipart file uploads, control request body size, and keep temporary files under control.
---

# Request Bodies & Uploads

## Body size limit

Runcobo reads at most **1 MiB** of a request body by default. Larger bodies are rejected with `413` and a `body_too_large` error — whether or not the client sent a `Content-Length`, and before the excess is buffered.

Change the limit by overriding `max_request_body_size`. In an area's class it applies to all of its actions; for one action, write that action [as a class](/guide/actions#an-action-as-a-class):

```crystal [src/actions/imports/create_import.cr]
class Imports::CreateImport < Blog::BaseAction
  post "/imports"
  before authenticate

  def max_request_body_size : Int64
    50_i64 * 1024 * 1024   # 50 MiB
  end

  call do
    file = upload("file")
    # ...
  end
end
```

The limit is checked when the body is read — see [When the body is read](#when-the-body-is-read).

## Uploading files

Send files as `multipart/form-data`. In the action, fetch them by field name:

```crystal [src/actions/avatars.cr]
abstract class Avatars < Blog::BaseAction
  post "/avatar", :create_avatar, before: authenticate do
    file = upload("avatar")   # exactly one file is required
    file.filename             # => "me.png" (as sent by the client)
    file.content_type         # => "image/png" (as sent by the client)
    file.size                 # => 48213 (bytes actually received)

    file.save("storage/avatars/#{UUID.random}.png")
    render_json({size: file.size}, status_code: 201)
  end
end
```

```sh
curl -H "Authorization: Bearer $BLOG_ADMIN_TOKEN" -F "avatar=@me.png" localhost:3000/avatar
```

The upload actions on this page run the blog's `authenticate` filter first, so only a client with the admin token gets as far as reading the body.

| Method | Returns | Fails when |
| --- | --- | --- |
| `upload(name)` | One `Runcobo::UploadFile` | No file (`missing`), several files (`multiple_values`), or the field is a plain text field (`invalid_type`) |
| `uploads(name)` | `Array(Runcobo::UploadFile)`, possibly empty | The field is a plain text field |

Failures are reported as normal validation errors with `"source": "file"` and status `422`.

A file input the user left empty — browsers send it with an empty filename and no content — is treated as absent.

### Files and fields together

Validate the text fields of a multipart form with a contract, and fetch the files with `upload`:

```crystal [src/contracts/attachments/create_attachment_contract.cr]
class Attachments::CreateAttachmentContract < RequestValidation::Contract
  schema do
    required :post_id, Int64 # from the path
    required :title, String, filled: true
    optional :tags, Array(String)
  end
end
```

```crystal [src/actions/attachments.cr]
abstract class Attachments < Blog::BaseAction
  post "/posts/:post_id/attachments", :create_attachment, before: authenticate do
    input = validate(CreateAttachmentContract)
    file = upload("file")
    path = "storage/attachments/#{UUID.random}#{File.extname(file.filename)}"
    file.save(path)
    render_json({title: input.title, tags: input.tags, path: path}, status_code: 201)
  end
end
```

```sh
curl -H "Authorization: Bearer $BLOG_ADMIN_TOKEN" -F title="Q3 report" -F tags=finance -F tags=q3 -F file=@report.pdf localhost:3000/posts/1/attachments
```

### `UploadFile`

| Member | Description |
| --- | --- |
| `filename` | Client-provided name. **Never trust it** as a path. |
| `content_type` | Client-provided type, `application/octet-stream` if absent. Don't trust it for security decisions. |
| `size` | Bytes received |
| `file` | The open temporary `File`, e.g. to stream it to object storage |
| `save(path)` | Atomically copies the upload to `path` (written to a temp file in the same directory, then renamed) |

::: warning Temporary files are deleted after the request
Uploads are stored in temporary files that Runcobo deletes when the request ends — after success, errors, or an early `byebye`. Call `save` (or finish reading `file`) inside the action.
:::

### Limits

Besides the byte limit, a single request may contain at most **100 files** and **1,000 form fields**. Exceeding either returns `413` with `too_many_files` or `too_many_fields`. A malformed multipart body returns `400` with `invalid_multipart`.

## Reading the raw body

`raw_body` returns the body as a `String`, reading it on first use within the [size limit](#body-size-limit). It works in a `before` filter too, so a filter can check a webhook signature before the action runs:

```crystal [src/contracts/webhooks/receive_payment_contract.cr]
class Webhooks::ReceivePaymentContract < RequestValidation::Contract
  schema do
    required :id, String, filled: true
    required :type, String, filled: true
  end
end
```

```crystal [src/actions/webhooks.cr]
require "openssl/hmac"
require "crypto/subtle"

abstract class Webhooks < Blog::BaseAction
  post "/webhooks/payments", :receive_payment, before: verify_signature do
    input = validate(ReceivePaymentContract)
    # ...
  end

  private def verify_signature
    expected = OpenSSL::HMAC.hexdigest(:sha256, ENV["WEBHOOK_SECRET"], raw_body || "")
    given = request.headers["X-Signature"]? || ""
    unless Crypto::Subtle.constant_time_compare(expected, given)
      render_plain "invalid signature", status_code: 400
      return byebye
    end
  end
end
```

Multipart bodies are streamed to temporary files and are never cached as a string, so `raw_body` stays `nil` for them.

## When the body is read

Runcobo reads the body the first time something needs it — `validate`, `upload`, `uploads` or `raw_body` — and checks the size limit, media type and JSON then. Until then, nothing is read:

- **Authenticate first.** `before` filters run before the action, so a filter that rejects the request — like the `authenticate` filter of the upload actions above — stops an unauthenticated client before the server reads a large body or writes a temporary file.
- An action that never reads its input ignores the body. The server discards it when the response is sent.
- The body is read once, however many times `validate`, `raw_body` and `upload` are called.

## Media types

| Body type | `Content-Type` |
| --- | --- |
| JSON | `application/json`, or any `application/*+json` such as `application/vnd.api+json` |
| Form | `application/x-www-form-urlencoded` |
| Multipart | `multipart/form-data; boundary=...` |

Parameters like `; charset=utf-8` are ignored, and matching is case-insensitive. A request with a body of any other `Content-Type` gets `415 unsupported_media_type`.
