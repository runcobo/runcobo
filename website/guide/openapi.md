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
| Tags | The parent modules: `Posts::CreatePost` → `Posts`, `V1::Posts::CreatePost` → `V1/Posts` |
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
| `document :admin` | Put the operation in a document listed under `documents` |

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

## Examples and Apifox

Request and response examples are assembled from `eg:`: the request body from the contract's fields and files, responses from the template's declared structure (one item per array, partials expanded). A field without `eg:` gets a placeholder such as `"string"` or `0`, or its first enum value. Examples are checked against the field's type and constraints.

With `apifox: true` (the default), the document also carries `x-apifox-orders` (field order as written), `x-apifox-enum` (each `enum:` value with its meaning) and `x-apifox-folder` (`Admin::Posts::CreatePost` → `Admin/Posts`). An `ext:` with the same key wins.

## Checks

`cobo openapi` checks the declarations against the code and writes nothing when a check fails. Each problem names the file and line and how to fix it.

| Check | Default | `strict: true` |
| --- | --- | --- |
| A template declares a field it never writes with `json.` | fails | fails |
| A contract's `openapi` block names a field missing from `schema` | fails | fails |
| `enum:` keys differ from `allowed_values`, or an `eg:` doesn't fit its field | fails | fails |
| `in: :path` without that route parameter | fails | fails |
| `upload("...")`/`uploads("...")` names differ from the `file` declarations | fails | fails |
| Writing what a convention gives, such as `request` with the conventional contract or `response 200` with the same-name template | fails | fails |
| Fields without `desc:` or `eg:`, responses whose template has no `openapi` block | listed | fails |
| The same field name with several descriptions | listed | fails unless named in `allow_variants` |
| A route parameter without a contract field; template fields left undeclared | noted | noted |

```sh
bin/cobo openapi --check                     # in CI: fails on a failed check or an outdated committed document
bin/cobo openapi --explain posts.createPost  # where each part of one operation comes from
```

`--explain` lists every convention and declaration an operation uses, with file and line, and the template fields it leaves undeclared.

### In tests

With OpenAPI on, `bin/cobo test` compiles the specs with `-Druncobo_test`, and every request an action handles is checked against the declarations:

- a rendered template must match its `openapi` block: types, required fields, `null` only where `nullable: true`, values within `enum:`;
- the response status must be declared (or given by a convention or `default_responses`);
- request fields must be where the document puts them: a documented query field sent in a JSON body fails;
- uploaded files must be declared with `file`;
- `validate` must use the documented contract.

Mismatches don't stop a test: once the summary is printed, each one is listed with its test, and the run fails. Framework errors (no route, body too large, unhandled exceptions) aren't checked. Builds without the flag don't contain this code.

## AI assistants

`cobo add openapi` appends an OpenAPI section to `AGENTS.md` when the project has one: a complete example and the conventions above, so assistants write `openapi` blocks the way Runcobo expects.

## Configuration

```yaml
# config/openapi/openapi.yml
version: 3.1.0                    # or 3.0.3
format: json                      # or yaml
output: swagger/openapi.json
locales: [en]                     # the language written in code, then translations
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
strict: false                     # true turns listed findings into failures
allow_variants: [status]          # field names that may have several descriptions
apifox: true                      # x-apifox-orders, x-apifox-enum and x-apifox-folder
```

Without `error_response`, 422 responses use the built-in `ValidationErrors` structure (`{errors: [{source, path, code, params}]}`) and other error responses have no body. `when: authenticated` limits a default response to actions with security.

The error template named by `error_response` is always the `Error` component. Other component names come from their source: the partial `users/partials/user` is `User`, the template `posts/create_post.jbuilder` is `CreatePostResponse`, and the contract `Posts::CreatePostContract` is `CreatePost`. Names that would collide get their area as a prefix, such as `Admin.User`.

## Translations

The language written in code is the first of `locales`. Each further locale gets its own document, such as `swagger/openapi.ja.json`, from `config/openapi/locales/<locale>.yml`:

```yaml
# config/openapi/locales/ja.yml
CreatePost.title: {source: "Title, unique per author", text: タイトル（同じ作者内で重複不可）}
CreatePost.status: {source: Post status, text: 記事のステータス, enum: {draft: 下書き, published: 公開済み}}
CreatePostResponse.title: {source: Title, text: タイトル}
User.name: {source: Nickname, text: ニックネーム}
operations.posts.createPost: {source: Create a post, text: 記事作成}
```

| Key | Text |
| --- | --- |
| `<Component>.<field path>` | A field of a contract, template or partial, named as in the document (`CreatePost`, `CreatePostResponse`, `User`); in a document under `documents`, every key starts with its name (`v2.User.name`) |
| `operations.<operationId>` | Summary; `.desc` is the description, `.responses.<status>` a response, `.files.<name>` a file of an action without a contract |
| `headers.<name>`, `responses.<status>` | Headers and `default_responses` from `openapi.yml` |
| `info.title`, `info.description`, `tags.<name>` | Document title, description and tag descriptions |

`source` is the text the translation was made from. When the code's text changes, the entry is listed as needing a new translation and the document uses the code's text until then; missing translations also fall back to it. Add `eg:` to an entry to translate an example.

```sh
bin/cobo openapi --extract ja   # append entries for every untranslated text
```

`--extract` fills in an entry when the same source is already translated elsewhere in the file; the rest have an empty `text`. Missing, outdated and unused translations are listed by `cobo openapi` and fail with `strict: true`.

## Several documents

```yaml
documents:
  v1:
    prefix: /api/v1                       # swagger/openapi.v1.json
    info: {version: 1.9.0}
  v2:
    prefix: /api/v2
    info: {title: Blog API V2, version: 2.0.0}
    servers: [{url: https://v2.example.com}]
    error_response: v2/errors/show
    default_responses: {429: {desc: Too many requests}}
    headers: [{name: X-Signature, required: true, desc: Request signature}]
  partner: {output: swagger/partner.json}
```

An operation goes to the document whose `prefix` matches its path (the longest wins), or to the one its action names with `document :partner`; the rest stay in the main document. Each operation is in exactly one document.

A document starts from the global settings. Its `info` fields replace the global ones one by one; `servers`, `error_response`, `default_responses` and `headers` replace them whole, so `default_responses: {}` removes them. When every operation is in a listed document, the main document has none and isn't written.

Each document names its components on its own: `v1/posts/show.jbuilder` and `v2/posts/show.jbuilder` are both `ShowResponse` in their documents, and a new version never renames an older version's components. Translation keys of a listed document start with its name, such as `v2.ShowResponse.title`.

## OpenAPI 3.0.3 and YAML

`version: 3.0.3` writes OpenAPI 3.0.3 for tools that don't read 3.1: `nullable: true` instead of `null` types, boolean `exclusiveMinimum`, `format: binary` for files. `format: yaml` writes YAML, by default to `swagger/openapi.yaml`.

## Swagger UI

With OpenAPI on, `bin/cobo dev` builds the server with `-Druncobo_dev`, and `/docs` shows the documents `cobo openapi` wrote, with a menu for each document and locale. Run `bin/cobo openapi` to refresh them; the page doesn't regenerate them. Other builds, including production, don't contain `/docs`, and an application route at `/docs` takes precedence.

The page loads Swagger UI from the jsDelivr CDN. Where the CDN is slow or blocked, save the assets to `swagger/ui/` and commit them:

```sh
bin/cobo openapi --vendor-ui
```
