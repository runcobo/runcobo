---
description: Generate an OpenAPI document from routes, contracts and Jbuilder templates, without running tests or a database.
---

# OpenAPI Documents

`cobo openapi` writes an OpenAPI 3.1 document from your code. Nothing is described twice: routes come from the actions, parameter types and constraints from contracts, and response structures from the `openapi` blocks at the end of Jbuilder templates. Generating it needs neither tests nor a database.

| In the document | Comes from |
| --- | --- |
| Paths, security, headers, status codes | The action: its route and `openapi` block |
| Parameter types, constraints, required | The contract's `schema` |
| Parameter descriptions and examples | The contract's `openapi` block |
| Response structure | The template's `openapi` block |
| Error body | The template named by `error_response` in `openapi.yml` |
| Title, servers, security schemes | `config/openapi/openapi.yml` |

## Turn it on

```sh
bin/cobo add openapi   # writes config/openapi/openapi.yml and swagger/
bin/cobo openapi       # writes swagger/openapi.json
```

OpenAPI is on while `config/openapi/openapi.yml` exists; delete it to turn it off. The `openapi` blocks are documentation only: they never run while serving requests, and templates render exactly as before.

## A complete interface

```crystal
# src/actions/posts/create_post_contract.cr
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, max_size: 100
    optional :status, String, allowed_values: ["draft", "published"]
    optional :dry_run, Bool
  end

  openapi do
    field :title, desc: "Title, unique per author", eg: "First post"
    field :status, desc: "Post status", eg: "published", enum: {draft: "Draft", published: "Published"}
    field :dry_run, in: :query, desc: "Validate without saving", eg: false
  end
end
```

```crystal
# src/actions/posts/create_post.cr
class Posts::CreatePost < BaseAction
  post "/posts"

  call do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title, cover: uploads("cover").first?)
    render status_code: 201
  end

  openapi do
    summary "Create a post"
    file :cover, optional: true, desc: "Cover image", content_types: ["image/png", "image/jpeg"]
    response 201, :create_post
    response 409, desc: "The author already has a post with this title"
  end
end
```

```crystal
# src/actions/posts/create_post.jbuilder
json.id post.id
json.title post.title
json.review_score post.review_score   # not declared below, so not documented
json.author do |json|
  json.partial! "users/partials/user", user: post.author
end

openapi do
  field :id, Int64
  field :title, String, desc: "Title", eg: "First post"
  field :author, Object, desc: "Author" do
    partial "users/partials/user"
  end
end
```

Every `openapi` block is optional and goes after the code: below `call` in an action, below `schema` in a contract, at the end of a template.

## Conventions

| Convention | Meaning |
| --- | --- |
| Contract | `Posts::CreatePost` uses `Posts::CreatePostContract`; write `request OtherContract` otherwise, or `request nil` for no input |
| Parameter location | A field named like a route parameter → path; otherwise GET, HEAD and DELETE → query, POST, PUT and PATCH → body; override with `in:` |
| Default response | With a template named like the action and no other 2xx response, `response 200, :template` |
| Validation errors | Actions that use a contract get a 422 response |
| Tags | The outermost module |
| operationId | From the class name: `Posts::CreatePost` → `posts.createPost` |
| Common fields | `id`, `created_at` and `updated_at` have built-in descriptions |

`in:` only changes the document: `validate` still reads path, query and body together.

## Action declarations

| Declaration | Meaning |
| --- | --- |
| `summary "..."`, `desc "..."` | Operation summary and description |
| `request Contract` / `request nil` | A contract other than the conventional one, or none |
| `response 201, :template` | A success response whose body is a template's declared structure; a list means one of several |
| `response 404, desc: "..."` | An error response; its body is the `error_response` template |
| `response 204` | No body |
| `response 302, redirect: true` | Documents the `Location` header |
| `response 200, file: "application/pdf"` | A file download |
| `response 200, stream: "text/event-stream"` | A server-sent event stream |
| `file :cover` / `file :photos, Array` | Uploaded files (`upload` / `uploads`): `optional:`, `desc:`, `eg:`, `ext:`, `content_types:`; the body becomes `multipart/form-data` |
| `header "X-Device-Id", required: true, desc: "...", eg: "..."` | A request header |
| `security :bearer` / `security :api_key, :bearer` / `security nil` | Override the default security: one scheme, any of several, or public |
| `consumes "application/json", "application/x-www-form-urlencoded"` | Request body content types (default `application/json`) |
| `ext({"x-apifox-status" => "integrating"})` | Extensions; keys start with `x-` |
| `operation_id "..."`, `deprecated`, `hidden` | Override the operationId, mark as deprecated, or leave out of the document |

## Template declarations

| Written | Meaning |
| --- | --- |
| `field :name, Type` | A field that is always present |
| `optional: true` | The field may be missing |
| `nullable: true` | The value may be `null` |
| Types | `String`, `Bool`, `Int32`, `Int64`, `Float64`, `Time` (date-time string), `JSON::Any` (any value), `Array(String)` and other scalar arrays |
| `Object do ... end` / `Array do ... end` | A nested object, or an array of objects |
| `partial "users/partials/user"` | The structure declared in that partial, as a shared component; several are combined |
| `desc:`, `eg:`, `enum:`, `ext:` | Description, example, values with their meanings (a literal hash), extensions |

A template has at most one `openapi` block, at the top level. Fields the template writes but doesn't declare stay out of the document. A partial declares its own fields once, and every template that renders it writes `partial "path"` in the matching place.

## Configuration

```yaml
# config/openapi/openapi.yml
version: 3.1.0
output: swagger/openapi.json
locales: [en]                     # the language written in code
info: {title: Blog API, version: 1.0.0}
servers:
  - {url: https://api.example.com}
security_schemes:
  bearer: {type: http, scheme: bearer, bearerFormat: JWT}
security: [bearer]                # default for every action
error_response: errors/show       # the template that describes every error body
default_responses:                # status codes every action may return
  401: {desc: Not signed in, when: authenticated}
headers:                          # headers every action takes
  - {name: X-Client-Version, desc: Client version, eg: "1.2.0"}
tags:
  - {name: Posts, description: Posts}
```

Without `error_response`, 422 responses use the built-in `ValidationErrors` structure (`{errors: [{source, path, code, params}]}`) and other error responses have no body. `when: authenticated` limits a default response to actions with security.

Component names come from their source: the partial `users/partials/user` is `User`, the template `posts/create_post.jbuilder` is `CreatePostResponse`, and the contract `Posts::CreatePostContract` is `CreatePost`. Names that would collide get their area as a prefix, such as `Admin.User`.

Translations, several documents, OpenAPI 3.0.3, YAML output, consistency checks and Swagger UI are planned but not available yet.
