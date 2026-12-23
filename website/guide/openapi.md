---
description: Generate OpenAPI documents from actions, contracts and Jbuilder templates, checked against the code and the tests.
---

# OpenAPI Documents

`cobo openapi` writes OpenAPI documents from your code, without running tests or a database. Each thing is written once: routes come from actions, parameter types from contracts, response structures from templates, and an `openapi do ... end` block after each one adds what code can't say, such as descriptions and examples.

```sh
bin/cobo add openapi   # writes config/openapi/openapi.yml; OpenAPI is on while it exists
bin/cobo openapi       # checks the declarations and writes swagger/openapi.json
```

The `openapi` blocks never run while serving requests, and templates render exactly as before.

## Example

The blog's `POST /posts`, with an `openapi` block added to each of its files:

```crystal [src/contracts/posts/create_post_contract.cr]
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
  end

  openapi do # no types: they come from schema
    field :title, desc: "Title", eg: "First post"
    field :body, desc: "Text of the post", eg: "Hello, Crystal."
  end
end
```

```crystal [src/actions/posts.cr]
abstract class Posts < Blog::BaseAction
  post "/posts", :create_post, before: authenticate do
    input = validate(CreatePostContract)
    post = store.create_post(title: input.title.strip, body: input.body)
    render status_code: 201
  end

  openapi :create_post do
    summary "Create a post"
    response 201, :create_post
    response 401, desc: "Missing or wrong admin token"
  end
end
```

```crystal [src/views/posts/create_post.jbuilder]
json.partial! "posts/partials/post", post: post
json.updated_at post.updated_at.to_rfc3339

openapi do # templates declare types
  partial "posts/partials/post" # described by the partial's own openapi block
  field :updated_at, Time
end
```

```crystal [src/views/posts/partials/post.jbuilder]
# locals: post
json.id post.id
json.title post.title
json.body post.body
json.created_at post.created_at.to_rfc3339

openapi do
  field :id, Int64
  field :title, String, desc: "Title", eg: "First post"
  field :body, String, desc: "Text of the post", eg: "Hello, Crystal."
  field :created_at, Time
end
```

The route, the request body's types and constraints, the `422` for invalid input, the tag `Posts` and the operation ID `posts.createPost` all come from the code. A field a template writes but its block doesn't declare is left out of the document; `cobo openapi` counts such templates, and `--explain` names the fields.

## Conventions

What a convention gives is never written; writing it anyway is an error.

| Part | Convention |
| --- | --- |
| Contract | `Posts::CreatePost` uses `Posts::CreatePostContract` if it exists |
| Parameter location | Route parameter → path; GET, HEAD, DELETE → query; POST, PUT, PATCH → body |
| Success response | A template named after the action → `response 200, :template` |
| Validation errors | Actions with a contract → 422 |
| Tags | Parent modules: `Posts::CreatePost` → `Posts`, `V1::Posts::CreatePost` → `V1/Posts` |
| operationId | `Posts::CreatePost` → `posts.createPost` |
| Common fields | `id`, `created_at`, `updated_at` have built-in descriptions |

`in:` only changes the document; `validate` still reads path, query and body together.

## Declarations

Each `openapi` block goes after the code it describes: after `schema` in a contract, below its action as `openapi :create_post do`, and at the end of a template, at the top level. A name that no action above it has is a compile error. In an [action written as a class](/guide/actions#an-action-as-a-class), write `openapi do` after `call`. The options `desc:` (a description), `eg:` (an example) and `ext:` (extensions, a hash whose keys start with `x-`) mean the same in all three.

### Contract

Types and constraints come from `schema`, so a contract's block only documents its fields:

```crystal
# for a schema with optional :status, String, allowed_values: ["draft", "published"]
#              and optional :dry_run, Bool
openapi do
  field :status, desc: "Post status", eg: "published", enum: {draft: "Draft", published: "Published"}
  field :dry_run, in: :query, desc: "Validate without saving", eg: false
end
```

| Option | Meaning |
| --- | --- |
| `desc:`, `eg:` | Description and example |
| `enum:` | A literal hash of the `allowed_values` and what each means; its keys must match `allowed_values` |
| `in: :query`, `:body`, `:path` | Where the document places the field, instead of the conventional location |
| `ext:` | Extensions |

Request headers aren't contract fields; declare them in the action with `header`.

### Template

A template's block declares the type of each field it writes:

| Declaration | Meaning |
| --- | --- |
| `field :name, Type` | `String`, `Bool`, `Int32`, `Int64`, `Float64`, `Time`, `JSON::Any`, or an array of one, such as `Array(String)` |
| `field :name, Object do ... end` | A nested object, declared inside the block |
| `field :name, Array do ... end` | An array of objects, each declared inside the block |
| `partial "path"` | Inserts a partial's declared fields, at the top level or inside `Object` and `Array` |
| `optional: true` | The field may be missing |
| `nullable: true` | The field may be `null` |
| `desc:`, `eg:`, `ext:` | Description, example, extensions |
| `enum:` | A literal hash of the field's values and what each means |

One block per template.

### Action

| Declaration | Meaning |
| --- | --- |
| `summary "..."`, `desc "..."` | Summary and description |
| `request OtherContract` / `request nil` | A contract other than the conventional one, or none |
| `response 201, :template` | A success body from a template; a list means one of several |
| `response 404, desc: "..."` | An error; the body is the `error_response` template |
| `response 204` · `response 302, redirect: true` · `response 200, file: "application/pdf"` · `response 200, stream: "text/event-stream"` | No body, redirect, download, event stream |
| `file :cover` / `file :photos, Array` | Uploads, with `optional:`, `content_types:`; the body becomes `multipart/form-data` |
| `header "X-Device-Id", required: true` | A request header |
| `security :bearer` / `security nil` | Override the default security, or make the action public |
| `consumes "application/x-www-form-urlencoded"` | Request content types (default JSON) |
| `operation_id "..."`, `deprecated`, `hidden`, `document :admin` | Rename, deprecate, leave out, or place in another document |
| `ext({"x-apifox-status" => "integrating"})` | Extensions |

Examples in the document are built from `eg:`, with placeholders such as `"string"` for the rest.

The document also carries extensions for [Apifox](https://apifox.com), an API design and testing tool, so it keeps field order, enum meanings and folders on import: `x-apifox-orders`, `x-apifox-enum` and `x-apifox-folder`. Set `apifox: false` in the configuration to leave them out.

## Checks

`cobo openapi` writes nothing when a check fails; each error names the file and line and how to fix it.

- **Always fail:** a declared template field the template never writes; a contract doc for a field missing from `schema`; `enum:` keys that differ from `allowed_values`; an `eg:` that doesn't fit its field; `in: :path` without that route parameter; `upload`/`uploads` names that differ from `file` ([see below](#uploads-in-helpers)); repeating a convention.
- **Listed, fail with `strict: true`:** fields without `desc:` or `eg:`, templates without an `openapi` block, a field name with several descriptions (unless in `allow_variants`), missing or outdated translations.

```sh
bin/cobo openapi --check                     # CI: fails on a failed check or an outdated committed document
bin/cobo openapi --explain posts.createPost  # where each part of an operation comes from
```

With OpenAPI on, `bin/cobo test` also checks every request the specs make: rendered templates must match their declarations, statuses must be declared (except the framework's own answers to a request it can't read, a bad pagination cursor, a cross-site session request or a rate limit), the validated contract must be the documented one, fields must be where the document puts them, and uploads must be declared. Mismatches are listed after the summary and fail the run.

### Uploads in helpers

`file` is checked against the `upload` and `uploads` calls inside the action's own block. A call moved into a private method isn't seen, and the check reports the file as never uploaded. Call `upload` in the block and pass the file on:

```crystal
put "/avatar", :update_avatar, before: authenticate do
  store_avatar(upload("avatar"))
  render_empty status_code: 204
end
```

## Configuration

```yaml
# config/openapi/openapi.yml
version: 3.1.0                    # or 3.0.3
format: json                      # or yaml
output: swagger/openapi.json      # the default; .yaml with format: yaml
locales: [en]                     # the language in code, then translations
info: {title: Blog API, version: 1.0.0}
servers: [{url: https://api.example.com}]
security_schemes:
  bearer: {type: http, scheme: bearer, bearerFormat: JWT}
security: [bearer]                # default for every action
error_response: errors/show       # the template describing every error body
default_responses:                # statuses every action may return
  401: {desc: Not signed in, when: authenticated}
headers: [{name: X-Client-Version, desc: Client version, eg: "1.2.0"}]
tags:                             # descriptions for the tags
  - {name: Posts, description: Writing and reading posts}
strict: false
```

- **`default_responses`** adds each status to every operation that doesn't declare it. `when: authenticated` — the only value `when:` accepts — limits it to operations that require security: through `security` here, or `security :scheme` in the action. An action with `security nil`, or every action when `security` isn't set, doesn't get it.
- **`tags`** only describes tags; it doesn't assign them. Each operation's tag always comes from its parent modules (see [Conventions](#conventions)), so use the same names, such as `Posts`. The list is written as the document's `tags`, in this order, and each `description` can be [translated](#translations) under `tags.<name>`.
- **`apifox: false`** leaves out the Apifox extensions.

Without `error_response`, 422 uses the built-in `ValidationErrors` structure and other errors have no body. Components are named after their source: `posts/partials/post` → `Post`, `posts/create_post.jbuilder` → `CreatePostResponse`, `Posts::CreatePostContract` → `CreatePost`, the error template → `Error`; colliding names get their area, such as `Admin.Post`.

## Several documents and versions

```yaml
documents:
  v1: {prefix: /api/v1, info: {version: 1.9.0}}             # swagger/openapi.v1.json
  v2:
    prefix: /api/v2
    info: {title: Blog API V2, version: 2.0.0}
    servers: [{url: https://v2.example.com}]
    error_response: v2/errors/show
    default_responses: {}
    headers: [{name: X-Signature, required: true}]
```

An operation goes to the document with the longest matching `prefix`, or the one its action names with `document :v2`; the rest stay in the main document, which isn't written when it's empty. A document inherits the global settings: its `info` fields override one by one, and `servers`, `error_response`, `default_responses` and `headers` replace them whole. Component names are decided per document, so a new version never renames an older one's.

## Translations

Each locale after the first gets its own document, such as `swagger/openapi.ja.json`, from `config/openapi/locales/ja.yml`:

```yaml
CreatePost.title: {source: Title, text: タイトル}
CreatePost.body: {source: Text of the post, text: 本文}
operations.posts.createPost: {source: Create a post, text: 記事作成}
```

A field with `enum:` takes an `enum:` hash too, translating each value's meaning.

Keys are `<Component>.<field path>`, `operations.<operationId>` (with `.desc`, `.responses.<status>`), `headers.<name>`, `responses.<status>`, `info.title` and `tags.<name>`; in a document under `documents` they start with its name, such as `v2.Post.title`. When the code's text changes, the entry no longer matches its `source` and is listed; until it's updated, the code's text is used. `bin/cobo openapi --extract ja` appends the missing entries, filling in any source already translated elsewhere.

## Swagger UI

The app serves Swagger UI at `/docs` with every document and locale `cobo openapi` wrote, in development and in production, while `config/openapi/openapi.yml` exists. `cobo add deploy`'s scripts ship `config/openapi/` and `swagger/` with each release. An application route at `/docs` takes precedence. It loads Swagger UI from jsDelivr; where the CDN is slow, `bin/cobo openapi --vendor-ui` saves the assets to `swagger/ui/`.

`cobo add openapi` also appends these conventions to an existing `AGENTS.md`, so AI assistants write `openapi` blocks the same way.
