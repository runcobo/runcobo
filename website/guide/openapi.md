---
description: Get Swagger UI and OpenAPI documents from your actions, contracts and templates, checked against the code and your specs.
---

# OpenAPI Documents

Runcobo can write your API's documentation from the code you already have. Routes come from actions, input types and limits from contracts. You add what code can't say, such as descriptions and examples.

```sh
bin/cobo add openapi   # turn it on
bin/cobo openapi       # write swagger/openapi.json
```

Open [http://localhost:3000/docs](http://localhost:3000/docs) for Swagger UI. Run `bin/cobo openapi` again when the API changes. It needs no database and runs no tests.

## Describe an endpoint

Add an `openapi` block to each file of the endpoint. None of them runs while the app serves requests.

**The action** says what the endpoint is for and how it can answer:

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

**The contract** already has types and limits, so it only describes the fields:

```crystal [src/contracts/posts/create_post_contract.cr]
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
  end

  openapi do
    field :title, desc: "Title", eg: "First post"
    field :body, desc: "Text of the post", eg: "Hello, Crystal."
  end
end
```

**The template** lists the type of each field it writes:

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

```crystal [src/views/posts/create_post.jbuilder]
json.partial! "posts/partials/post", post: post

openapi do
  partial "posts/partials/post"
end
```

::: warning Undeclared response fields are left out
A template without an `openapi` block gives a response with no body in the document, and a field you forget to list is missing from it. `cobo openapi` tells you when that happens, and `--explain` names the fields.
:::

## What you don't have to write

These come from the code. Writing one anyway is an error, so nothing is said twice.

| Part | Comes from |
| --- | --- |
| Input | The contract with the action's name |
| Where a field goes | The path if it's in the route. Otherwise the query for `GET`, `HEAD` and `DELETE`, and the body for `POST`, `PUT` and `PATCH` |
| Success | `200` with the template of the action's name. Declare another status, as with `201` above |
| `422` | Any action with a contract |
| Tag | The area: `Posts` |
| Operation ID | The action: `posts.createPost` |
| `id`, `created_at`, `updated_at` | Have a description built in |

## Keep it true

`cobo openapi` compares what you declared with the code. It stops, with the file and line, when a template never writes a field you listed, a contract has no such field, or an example doesn't fit its type.

Your specs check the rest. With OpenAPI on, `bin/cobo test` compares every request the specs make with the document. A status you didn't declare, a value of another type or a field in the wrong place fails the run.

In CI, make sure the committed document is current:

```sh
bin/cobo openapi --check
```

To see where each part of an operation comes from:

```sh
bin/cobo openapi --explain posts.createPost
```

## Reference: the action

The block goes below its action, as `openapi :create_post do`. In an action [written as a class](/guide/actions#an-action-as-a-class), it's `openapi do` after `call`.

| Write | For |
| --- | --- |
| `summary "..."`, `desc "..."` | What it does, short and long |
| `response 201, :template` | A success body from a template. A list means one of several |
| `response 404, desc: "..."` | An error |
| `response 204` | No body |
| `response 302, redirect: true` | A redirect |
| `response 200, file: "application/pdf"` | A download |
| `response 200, stream: "text/event-stream"` | An event stream |
| `request OtherContract`, `request nil` | Another contract, or none |
| `file :cover`, `file :photos, Array` | Uploads, with `optional:` and `content_types:` |
| `header "X-Device-Id", required: true` | A request header |
| `security :bearer`, `security nil` | How to sign in, or that it's public |
| `consumes "application/x-www-form-urlencoded"` | A body that isn't JSON |
| `operation_id "..."`, `deprecated`, `hidden` | Rename, deprecate or leave out |
| `document :admin` | Put it in [another document](#several-documents) |
| `ext({"x-apifox-status" => "integrating"})` | Extensions |

::: warning Call `upload` in the action's own block
`file` is compared with the `upload` calls inside the action. One moved to a private method isn't seen, and the check says the file is never uploaded. Fetch it in the block and pass it on: `store_avatar(upload("avatar"))`.
:::

## Reference: fields

In all three blocks, `desc:` describes, `eg:` gives an example and `ext:` adds extensions.

**In a contract,** after `schema`:

| Option | For |
| --- | --- |
| `enum: {draft: "Draft", published: "Published"}` | What each of the `allowed_values` means. The names must match |
| `in: :query`, `:body`, `:path` | Show the field somewhere else in the document. `validate` still reads it from anywhere |

**In a template,** at the end of the file:

| Write | For |
| --- | --- |
| `field :name, Type` | `String`, `Bool`, `Int32`, `Int64`, `Float64`, `Time`, `JSON::Any`, or an array such as `Array(String)` |
| `field :name, Object do ... end` | An object, with its fields inside |
| `field :name, Array do ... end` | An array of objects |
| `partial "path"` | The fields of a partial |
| `optional: true`, `nullable: true` | It may be missing, or `null` |
| `enum:` | The values and what each means |

## Settings

`cobo add openapi` writes `config/openapi/openapi.yml`. OpenAPI is on while that file exists.

```yaml [config/openapi/openapi.yml]
version: 3.1.0                    # or 3.0.3
format: json                      # or yaml
output: swagger/openapi.json
info: {title: Blog API, version: 1.0.0}
servers: [{url: https://api.example.com}]
security_schemes:
  bearer: {type: http, scheme: bearer, bearerFormat: JWT}
security: [bearer]                # for every action
error_response: errors/show       # the template that describes every error body
default_responses:                # statuses every action may return
  401: {desc: Not signed in, when: authenticated}
headers: [{name: X-Client-Version, desc: Client version, eg: "1.2.0"}]
tags:
  - {name: Posts, description: Writing and reading posts}
locales: [en]                     # the language in the code, then translations
strict: false
```

- **`error_response`**: without it, a `422` is described by Runcobo's own error format, and other errors have no body.
- **`default_responses`**: `when: authenticated` limits a status to actions with `security`.
- **`tags`** describes the tags. It doesn't assign them.
- **`strict: true`** also fails on missing descriptions, examples, `openapi` blocks and translations, which are only listed otherwise.
- **`apifox: false`** leaves out extensions for [Apifox](https://apifox.com), which keep the order of fields, the meaning of enums and folders.

## Swagger UI

`/docs` shows every document, in development and in production, while OpenAPI is on. An action of your own at `/docs` replaces it. The [deploy scripts](/guide/deployment) ship the files it needs.

It loads Swagger UI from the jsDelivr CDN. To serve it yourself, run `bin/cobo openapi --vendor-ui`.

## Several documents

Split an API by version or audience:

```yaml [config/openapi/openapi.yml]
documents:
  v1: {prefix: /api/v1, info: {version: 1.9.0}}             # swagger/openapi.v1.json
  v2:
    prefix: /api/v2
    info: {title: Blog API V2, version: 2.0.0}
    servers: [{url: https://v2.example.com}]
    error_response: v2/errors/show
```

An action goes to the document with the longest matching `prefix`, or the one it names with `document :v2`. The rest stay in the main one. Each document starts from the global settings. `info` is changed field by field; `servers`, `error_response`, `default_responses` and `headers` are replaced whole.

## Translations

List a second language in `locales`, and it gets its own file, such as `swagger/openapi.ja.json`:

```yaml [config/openapi/locales/ja.yml]
CreatePost.title: {source: Title, text: タイトル}
CreatePost.body: {source: Text of the post, text: 本文}
operations.posts.createPost: {source: Create a post, text: 記事作成}
```

`bin/cobo openapi --extract ja` adds the entries you're missing. When the text in the code changes, the entry no longer matches its `source`: it's listed, and the original text is used until you update it.

Keys start with the component (`CreatePost.title`), or with `operations.`, `headers.`, `responses.`, `info.` or `tags.`. In one of several documents, they start with its name, as in `v2.Post.title`.
