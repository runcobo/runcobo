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

```crystal
# src/actions/posts/create_post_contract.cr
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, max_size: 100
    optional :status, String, allowed_values: ["draft", "published"]
    optional :dry_run, Bool
  end

  openapi do # no types: they come from schema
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
    file :cover, optional: true, desc: "Cover image", content_types: ["image/png"]
    response 201, :create_post
    response 409, desc: "The author already has a post with this title"
  end
end
```

```crystal
# src/actions/posts/create_post.jbuilder
json.id post.id
json.title post.title
json.review_score post.review_score # not declared below, so not documented
json.author do |json|
  json.partial! "users/partials/user", user: post.author
end

openapi do # templates declare types
  field :id, Int64
  field :title, String, desc: "Title", eg: "First post"
  field :author, Object, desc: "Author" do
    partial "users/partials/user" # described by the partial's own openapi block
  end
end
```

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

All three blocks share the options `desc:`, `eg:` and `ext:` (extensions, keys start with `x-`); contract and template fields also take `enum:` (a literal hash of values and their meanings).

**Contract** — `field :name` with `desc:`, `eg:`, `enum:`, `ext:` and `in: :query | :body | :path`. Request headers are declared in the action with `header`.

**Template** — `field :name, Type`, with `optional: true` (may be missing) and `nullable: true` (may be `null`). Types are `String`, `Bool`, `Int32`, `Int64`, `Float64`, `Time`, `JSON::Any` and their arrays; `Object do ... end` and `Array do ... end` nest, and `partial "path"` inserts a partial's declared structure. One block per template, at the top level, at the end.

**Action**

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

Examples in the document are built from `eg:`, with placeholders such as `"string"` for the rest. Apifox extensions (`x-apifox-orders`, `x-apifox-enum`, `x-apifox-folder`) are added unless `apifox: false`.

## Checks

`cobo openapi` writes nothing when a check fails; each error names the file and line and how to fix it.

- **Always fail:** a declared template field the template never writes; a contract doc for a field missing from `schema`; `enum:` keys that differ from `allowed_values`; an `eg:` that doesn't fit its field; `in: :path` without that route parameter; `upload`/`uploads` names that differ from `file`; repeating a convention.
- **Listed, fail with `strict: true`:** fields without `desc:` or `eg:`, templates without an `openapi` block, a field name with several descriptions (unless in `allow_variants`), missing or outdated translations.

```sh
bin/cobo openapi --check                     # CI: fails on a failed check or an outdated committed document
bin/cobo openapi --explain posts.createPost  # where each part of an operation comes from
```

With OpenAPI on, `bin/cobo test` also checks every request the specs make: rendered templates must match their declarations, statuses must be declared, the validated contract must be the documented one, fields must be where the document puts them, and uploads must be declared. Mismatches are listed after the summary and fail the run.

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
strict: false
```

Without `error_response`, 422 uses the built-in `ValidationErrors` structure and other errors have no body. Components are named after their source: `users/partials/user` → `User`, `posts/create_post.jbuilder` → `CreatePostResponse`, `Posts::CreatePostContract` → `CreatePost`, the error template → `Error`; colliding names get their area, such as `Admin.User`.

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
CreatePost.title: {source: "Title, unique per author", text: タイトル}
CreatePost.status: {source: Post status, text: ステータス, enum: {draft: 下書き, published: 公開済み}}
operations.posts.createPost: {source: Create a post, text: 記事作成}
```

Keys are `<Component>.<field path>`, `operations.<operationId>` (with `.desc`, `.responses.<status>`), `headers.<name>`, `responses.<status>`, `info.title` and `tags.<name>`; in a document under `documents` they start with its name, such as `v2.User.name`. When the code's text changes, the entry no longer matches its `source` and is listed; until it's updated, the code's text is used. `bin/cobo openapi --extract ja` appends the missing entries, filling in any source already translated elsewhere.

## Swagger UI

`bin/cobo dev` serves Swagger UI at `/docs` with every document and locale `cobo openapi` wrote. Only that development build contains it. It loads Swagger UI from jsDelivr; where the CDN is slow, `bin/cobo openapi --vendor-ui` saves the assets to `swagger/ui/`.

`cobo add openapi` also appends these conventions to an existing `AGENTS.md`, so AI assistants write `openapi` blocks the same way.
