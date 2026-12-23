---
description: Validate path, query and body input with request contracts and get typed values back.
---

# Request Contracts

A **request contract** describes the input an endpoint accepts. The action calls `validate` with it on its first line, and gets back a typed object — or, if the request doesn't fit, Runcobo answers with a structured error and the rest of the action never runs. Contracts come from the [request_validation](https://github.com/shootingfly/request-validation) library, which Runcobo installs for you.

<Flow>
  <FlowStep title="Collect" code="path · query · body" note="One contract covers the whole request." />
  <FlowStep title="Check" code="types · constraints · rules" note="Every problem is collected, not just the first." />
  <FlowStep title="Typed input" code="input.title : String" note="Or a 422 listing every error; the action stops." />
</Flow>

Contracts live in `src/contracts/`, in a folder per area, each named after its action ([more](/guide/project-structure#an-endpoint-and-its-files)):

```crystal [src/contracts/posts/create_post_contract.cr]
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, strip: true, max_size: 200
    required :body, String, filled: true, max_size: 20_000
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
end
```

After `validate`, `input.title` and `input.body` are `String`s. An optional field would be a `String?`.

## Reading input with `validate`

`validate` checks the **whole request** against the contract in one pass. Fields can come from any part of it:

| Part of the request | Example | Read when |
| --- | --- | --- |
| Path parameters | `/posts/:id` | Always |
| Query string | `?page=2&per_page=20` | Always |
| JSON body | `{"title": "Hello"}` | `Content-Type: application/json` (or `application/*+json`) |
| Form body | `title=Hello` | `application/x-www-form-urlencoded` or `multipart/form-data` |

So one contract describes everything an endpoint takes — the blog's `UpdatePost` contract lists both the `id` from the path and the fields from the body:

```crystal [src/contracts/posts/update_post_contract.cr]
class Posts::UpdatePostContract < RequestValidation::Contract
  schema do
    required :id, Int64                                               # from the path
    optional :title, String, filled: true, strip: true, max_size: 200 # from the body
    optional :body, String, filled: true, max_size: 20_000
  end
end
```

When the same field name appears in more than one place:

- a **path parameter** always wins;
- a **JSON body** value replaces a query value;
- a **form body** value is added alongside the query value, so a field sent in both fails with `multiple_values`.

A request body with any other `Content-Type` is rejected with `415`. Bodies are size-limited — see [Limits](#limits).

::: info Every method reads its body
`GET` and `HEAD` requests are read the same way as `POST`: a JSON or form body counts. See the [FAQ](/faq#does-a-get-request-accept-a-json-body) for when to use one.
:::

### When validation fails

`validate` raises, the action stops, and Runcobo responds with every problem it found — see [Error responses](#error-responses). Call it once, at the top of the action, before doing any work.

## Fields

```crystal
schema do
  required :name, Type, **options
  optional :name, Type, **options
end
```

### Types

| Type | From query, path and form | From JSON |
| --- | --- | --- |
| `String` | Kept as-is | Must be a JSON string |
| `Int32`, `Int64` | Decimal integer string, e.g. `"42"`, `"-7"` | Must be a JSON integer in range |
| `Float64` | Decimal or exponent string | JSON integer or float |
| `Bool` | Exactly `"true"` or `"false"` | Must be `true` or `false` |
| `Array(T)` of the above | Repeated keys: `?tag=a&tag=b` | A JSON array |
| Another contract | — | A nested JSON object |
| `Array(T)` of a contract | — | A JSON array of objects |
| `JSON::Any` | — | Any JSON value, unvalidated |

JSON input is **never coerced**: `{"age": "42"}` fails with `invalid_type`. Query and form values are strings by nature, so they are converted — strictly.

A scalar field sent twice (`?id=1&id=2`) fails with `multiple_values` instead of silently picking one.

### Required, optional and null

| Declaration | Field missing | Field is `null` | Output type |
| --- | --- | --- | --- |
| `required :age, Int32` | ❌ `missing` | ❌ `null_not_allowed` | `Int32` |
| `required :age, Int32, nullable: true` | ❌ `missing` | ✅ | `Int32?` |
| `optional :age, Int32` | ✅ | ❌ `null_not_allowed` | `Int32?` |
| `optional :age, Int32, nullable: true` | ✅ | ✅ | `Int32?` |

`required` only checks presence — an empty string `""`, `0` and `false` are all present. Use `filled: true` to reject empty strings.

### Missing vs null

Every field gets a `<name>_present?` method. It tells "the client didn't send it" apart from "the client sent `null`" — essential for `PATCH` endpoints:

```crystal
class Profiles::UpdateProfileContract < RequestValidation::Contract
  schema do
    optional :bio, String, nullable: true
  end
end

# {}            → bio_present? == false  → leave the bio alone
# {"bio": null} → bio_present? == true, bio == nil → clear the bio
# {"bio": "Hi"} → bio_present? == true, bio == "Hi" → update it
if input.bio_present?
  profile.bio = input.bio
end
```

### Constraints

Common checks can be declared on the field:

```crystal
schema do
  required :title, String, filled: true, strip: true, min_size: 3, max_size: 80
  required :quantity, Int64, gteq: 1, lteq: 100
  optional :ratio, Float64, gt: 0.0, lt: 1.0
  optional :tags, Array(String), max_size: 5, items: {filled: true, max_size: 30}
  optional :sort, String, allowed_values: ["newest", "oldest"]
end
```

| Option | Applies to | Fails with |
| --- | --- | --- |
| `filled: true` | strings, arrays | `filled` |
| `min_size:`, `max_size:`, `size:` | strings, arrays | `min_size`, `max_size`, `size` |
| `gt:`, `gteq:`, `lt:`, `lteq:` | numbers | `gt`, `gteq`, `lt`, `lteq` |
| `allowed_values: [...]` | strings | `enum` |
| `strip: true` | strings | — ignores surrounding whitespace *while checking*; the value itself is unchanged |
| `allow_blank: true` | strings, arrays | — skips the constraints for `""` or `[]` |
| `items: {...}` | arrays of scalars | the item's own codes, with its index in the path: `["tags", 2]` |

Constraint errors carry their limit in `params`: `{"code": "gteq", "params": {"num": 1}}`, or for `allowed_values`, `{"code": "enum", "params": {"list": "newest, oldest"}}`.

`items:` takes the same string and number options for each element, checked after the array's own constraints pass.

Sizes, bounds and `allowed_values` can also be constants, such as `allowed_values: SORTS` with `SORTS = ["newest", "oldest"]`.

Invalid declarations — an unknown option, `gt:` on a `String`, a negative size — are compile errors.

### Arrays and nested contracts

```crystal
class AddressContract < RequestValidation::Contract
  schema do
    required :city, String
    optional :zip, String
  end
end

class Orders::CreateOrderContract < RequestValidation::Contract
  schema do
    required :items, Array(Int64), filled: true
    required :shipping, AddressContract
  end
end
```

`input.shipping` is an `AddressContract::Output`, not a hash. A field can also hold an array of objects — `Array(AddressContract)`. Errors inside nested values report their full path, including array indexes:

```json
{"source": "request", "path": ["items", 1], "code": "invalid_type", "params": {"expected": "Int64"}}
{"source": "request", "path": ["shipping", "city"], "code": "missing", "params": {}}
```

Multi-dimensional arrays are not supported. `JSON::Any` is the escape hatch for free-form data; validate its shape yourself.

## Rules

Use `rule` for checks that involve several fields or business logic. List the fields it depends on; the block receives their converted values, then an `errors` object:

```crystal
class Users::CreateUserContract < RequestValidation::Contract
  schema do
    required :password, String, min_size: 12
    required :password_confirmation, String
    optional :referral_code, String
  end

  rule :password, :password_confirmation do |password, confirmation, errors|
    errors.add(:password_confirmation, :does_not_match) unless password == confirmation
  end

  rule :referral_code do |code, errors|
    if code && !code.starts_with?("REF-")
      errors.add(:referral_code, :invalid_format, {"prefix" => "REF-"} of String => RequestValidation::ErrorParam)
    end
  end
end
```

- A rule runs only when all its fields passed their type and constraint checks — you never see half-validated values.
- Required non-nullable fields arrive as `T`; optional or nullable ones as `T?`.
- `errors.add(field, code, params)` reports a field error; `errors.base(code)` reports an error about the whole input.
- `errors.present?(:field)` tells you whether a dependency was sent.
- A rule without fields is written `rule do |errors| ... end`.
- Exceptions raised inside a rule are **not** turned into validation errors; they propagate as real errors.

Error codes are yours to choose. Runcobo never includes the submitted values in error responses, so rules can safely check passwords and tokens.

## Unknown fields

By default, fields not declared in the contract are **stripped**: they're ignored and don't appear in `input`. To reject them with an `unexpected_key` error, pass `strict: true`:

```crystal
input = validate(CreatePostContract, strict: true)
```

Nested contracts always reject unknown keys, regardless of the parent's setting.

## Contracts with dependencies

Contracts are ordinary classes, so they can take constructor arguments. Pass `validate` an instance instead of the class:

```crystal [src/contracts/transfers/create_transfer_contract.cr]
class Transfers::CreateTransferContract < RequestValidation::Contract
  def initialize(@max_amount : Int64, unknown_keys : RequestValidation::UnknownKeys = :strip)
    super(unknown_keys: unknown_keys)
  end

  schema do
    required :amount, Int64, gt: 0
  end

  rule :amount do |amount, errors|
    errors.add(:amount, :over_limit) if amount > @max_amount
  end
end
```

```crystal [src/actions/transfers.cr]
abstract class Transfers < Blog::BaseAction
  post "/transfers", :create_transfer do
    input = validate(CreateTransferContract.new(transfer_limit))
    # ...
  end

  private def transfer_limit : Int64
    10_000_i64   # e.g. looked up for the signed-in account
  end
end
```

With an instance, the contract's own `unknown_keys` setting decides whether unknown fields are stripped or rejected.

## Error responses

Every failure is answered with a JSON body listing all problems:

```json
{
  "errors": [
    {"source": "request", "path": ["id"],    "code": "gt",     "params": {"num": 0}},
    {"source": "request", "path": ["title"], "code": "filled", "params": {}}
  ]
}
```

| Field | Meaning |
| --- | --- |
| `source` | `request` for contract errors; `json`, `form` or `body` when the body itself can't be read or isn't a JSON object; `file` for [uploads](/guide/uploads); `cursor` for a [pagination cursor](/guide/pagination); `headers` for a cross-site [session](/guide/cookies#session) request |
| `path` | Field names and array indexes to the offending value; `[]` means the input as a whole |
| `code` | A stable, machine-readable code — translate it on the client |
| `params` | Extra details, such as the expected type or a limit |

### Status codes

| Status | When | Codes |
| --- | --- | --- |
| `422` | The input doesn't satisfy the contract | `missing`, `invalid_type`, `null_not_allowed`, `multiple_values`, `unexpected_key`, constraint and rule codes |
| `422` | The JSON body isn't an object, e.g. an array | `expected_object` |
| `400` | The body can't be parsed | `invalid_json`, `invalid_multipart` |
| `413` | The body is too large | `body_too_large`, `too_many_files`, `too_many_fields` |
| `415` | A body with an unsupported `Content-Type` | `unsupported_media_type` |
| `422` | A pagination cursor that can't be read | `invalid_cursor` |
| `403` | A cross-site non-`GET` request that uses `session` | `cross_site_request` |

If the body can't be read (`400`, `413`, `415`) or isn't a JSON object (`expected_object`), that error is returned on its own; otherwise all contract errors are returned together.

### Customizing the response

Override `render_validation_errors` — in `Blog::BaseAction` to change it everywhere:

```crystal
abstract class Blog::BaseAction < ::BaseAction
  protected def render_validation_errors(issues : Array(Runcobo::Validation::Issue), *, status_code : Int32) : HTTP::Server::Context
    render_json({
      error:   "invalid_request",
      details: issues.map { |issue| {field: issue.path.join("."), code: issue.code} },
    }, status_code: status_code)
  end
end
```

Each `Runcobo::Validation::Issue` has `source`, `path`, `code` and `params`. To add text in the reader's language, map each code to a translation — see [Validation errors](/guide/i18n#validation-errors).

### Gathering input another way

Every `validate` reads its input from `contract_input` and turns the contract's errors into issues with `validation_issues`. Override them in a base action when an API keeps rules of its own, for example a service moved from another framework whose clients expect its parameter precedence and error order:

```crystal
abstract class Legacy::BaseAction < ::BaseAction
  # Query fields replace body fields here, the other way round from Runcobo's default.
  protected def contract_input : RequestValidation::SourcedInput | HTTP::Params | RequestValidation::Input
    params = request.runcobo_input.json(max_request_body_size, empty_object: true).as_h? || RequestValidation::Input.new
    request.query_params.each { |key, value| params[key] = JSON::Any.new(value) }
    params
  end

  # Errors in the order the contract declares its fields.
  protected def validation_issues(contract : RequestValidation::Contract, errors : Array(RequestValidation::Error)) : Array(Runcobo::Validation::Issue)
    names = contract.class.fields.map(&.name)
    ranked = super.map_with_index { |issue, index| { {names.index(issue.path.first?.to_s) || names.size, index}, issue } }
    ranked.sort_by!(&.[0]).map(&.[1])
  end
end
```

A `RequestValidation::Input` (`Hash(String, JSON::Any)`) is validated as JSON. Only the input changes: OpenAPI checks in specs, body limits and `render_validation_errors` work as before.

## Limits

Request bodies are capped at **1 MiB** by default. See [Request Bodies & Uploads](/guide/uploads#body-size-limit) to change it per action.
