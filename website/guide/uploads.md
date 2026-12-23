---
description: Accept file uploads, check webhook signatures against the raw body, and control how much a client may send.
---

# Uploads & Request Bodies

## Accept a file

`upload` returns the file sent under a name:

```crystal [src/actions/avatars.cr]
abstract class Avatars < Blog::BaseAction
  post "/avatar", :create_avatar, before: authenticate do
    file = upload("avatar")
    file.save("storage/avatars/#{UUID.random}.png")
    render_json({size: file.size}, status_code: 201)
  end
end
```

```sh
curl -H "Authorization: Bearer $BLOG_ADMIN_TOKEN" -F "avatar=@me.png" localhost:3000/avatar
```

If there's no file, or more than one, the client gets a `422` with `"source": "file"` and the code `missing` or `multiple_values`. A file input left empty in a browser counts as no file.

For any number of files, `uploads("photos")` returns an array, possibly empty.

::: warning Save it before the action ends
An upload is a temporary file, deleted when the request ends, whatever happens. Call `save`, or finish reading `file.file`, inside the action.
:::

### What a file has

| | |
| --- | --- |
| `save(path)` | Copies it to `path` in one step, so nobody sees half a file |
| `size` | Bytes received |
| `file` | The open temporary `File`, to stream it somewhere else |
| `filename` | The name the client gave. **Never use it as a path** |
| `content_type` | The type the client claimed. Don't rely on it for security |

### A file with other fields

Check the text fields with a contract, and fetch the file next to it:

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

```crystal [src/contracts/attachments/create_attachment_contract.cr]
class Attachments::CreateAttachmentContract < RequestValidation::Contract
  schema do
    required :post_id, Int64 # from the path
    required :title, String, filled: true
    optional :tags, Array(String)
  end
end
```

## Change the size limit

A body over **1 MiB** is refused with a `413` before the rest of it is read. To allow more for one action, write it [as a class](/guide/actions#an-action-as-a-class) and override `max_request_body_size`:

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

In an area's class, the method applies to all its actions. A request can also have at most 100 files and 1,000 form fields.

## Check a signature on the raw body

Webhooks are often signed. `raw_body` returns the body as a `String`, in a `before` filter too:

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

The body is read once and kept, so `validate` still works after it. A multipart form goes to temporary files instead, so there `raw_body` is `nil`.

## When the body is read

Not until something asks: `validate`, `upload`, `uploads` or `raw_body`. So a filter that refuses a request does it before the server reads a large file, and an action that needs no input ignores the body.

The `Content-Type` decides how it's read. Anything else gets a `415`:

| Body | `Content-Type` |
| --- | --- |
| JSON | `application/json`, or `application/` with `+json` at the end |
| Form | `application/x-www-form-urlencoded` |
| Files | `multipart/form-data` |
