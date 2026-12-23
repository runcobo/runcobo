---
description: Declare what an endpoint accepts, get typed values back, and let Runcobo answer bad requests.
---

# Request Contracts

A **contract** says what an endpoint accepts. `validate` checks the request against it and gives you typed values:

```crystal [src/contracts/posts/create_post_contract.cr]
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, max_size: 200
    optional :tags, Array(String), max_size: 5
  end
end
```

```crystal [src/actions/posts.cr]
post "/posts", :create_post do
  input = validate(CreatePostContract)
  input.title   # String
  input.tags    # Array(String)?
end
```

If anything is wrong, Runcobo answers with a `422` that lists every problem, and the rest of the block doesn't run:

```json
{"errors": [{"source": "request", "path": ["title"], "code": "missing", "params": {}}]}
```

Call `validate` once, on the first line, before doing any work. Contracts come from the [request_validation](https://github.com/shootingfly/request-validation) library, which Runcobo installs for you.

## One contract, the whole request

A contract doesn't care where a field comes from. Path, query and body are read together:

```crystal
schema do
  required :id, Int64                      # from the path, /posts/:id
  optional :notify, Bool                   # from the query, ?notify=true
  optional :title, String, filled: true    # from the body
end
```

The body can be JSON, a form or a multipart form. When the same name appears twice, a path parameter always wins, and a JSON body wins over the query. A form value sent next to a query value of the same name fails with `multiple_values`.

`GET` and `HEAD` bodies are read too; [the FAQ](/faq#does-a-get-request-accept-a-json-body) says when that's useful. Bodies are limited to 1 MiB unless you [change it](/guide/uploads#change-the-size-limit).

## Required, optional and `null`

| Declaration | Left out | `null` | You get |
| --- | --- | --- | --- |
| `required :age, Int32` | ❌ `missing` | ❌ `null_not_allowed` | `Int32` |
| `required :age, Int32, nullable: true` | ❌ `missing` | ✅ | `Int32?` |
| `optional :age, Int32` | ✅ | ❌ `null_not_allowed` | `Int32?` |
| `optional :age, Int32, nullable: true` | ✅ | ✅ | `Int32?` |

`required` only asks that the field is there. An empty string passes, so add `filled: true` to refuse it.

### "Not sent" or `null`?

In a `PATCH`, leaving a field out and setting it to `null` mean different things. Every field has a `_present?` method that tells them apart:

```crystal
optional :bio, String, nullable: true
```

| The client sends | `bio_present?` | `bio` | Meaning |
| --- | --- | --- | --- |
| `{}` | `false` | `nil` | Leave it alone |
| `{"bio": null}` | `true` | `nil` | Clear it |
| `{"bio": "Hi"}` | `true` | `"Hi"` | Change it |

[Partial updates](/guide/query-recipes#partial-updates) shows the query that goes with it.

## Types

| Type | In a path, query or form | In JSON |
| --- | --- | --- |
| `String` | Any text | A string |
| `Int32`, `Int64` | `42`, `-7` | An integer in range |
| `Float64` | A decimal or exponent | Any number |
| `Bool` | Exactly `true` or `false` | `true` or `false` |
| `Array(T)` of these | `?tag=a&tag=b` | An array |
| Another contract, or an array of one | — | An object, or an array of them |
| `JSON::Any` | — | Anything, unchecked |

JSON is taken at its word: `{"age": "42"}` fails with `invalid_type`, because a string isn't a number. Everything in a URL or a form is text, so there `42` is converted, strictly.

Sending a single value twice (`?id=1&id=2`) fails with `multiple_values`. Runcobo doesn't pick one for you.

## Constraints

```crystal
schema do
  required :title, String, filled: true, strip: true, min_size: 3, max_size: 80
  required :quantity, Int64, gteq: 1, lteq: 100
  optional :sort, String, allowed_values: ["newest", "oldest"]
  optional :tags, Array(String), max_size: 5, items: {filled: true, max_size: 30}
end
```

| Option | For | Error code |
| --- | --- | --- |
| `filled: true` | Strings, arrays | `filled` |
| `min_size:`, `max_size:`, `size:` | Strings, arrays | the option's name |
| `gt:`, `gteq:`, `lt:`, `lteq:` | Numbers | the option's name |
| `allowed_values: [...]` | Strings | `enum` |
| `items: {...}` | Each element of an array | the element's code, with its index: `["tags", 2]` |
| `strip: true` | Strings | none: it ignores surrounding spaces while checking |
| `allow_blank: true` | Strings, arrays | none: it skips the checks for `""` or `[]` |

`strip: true` doesn't change the value. Call `.strip` before you save it.

Values can be constants, such as `allowed_values: SORTS`. An option that makes no sense, such as `gt:` on a `String`, doesn't compile.

## Objects inside objects

Use a contract as a type:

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

`input.shipping.city` is a `String`. Errors say exactly where they are:

```json
{"source": "request", "path": ["items", 1], "code": "invalid_type", "params": {"expected": "Int64"}}
{"source": "request", "path": ["shipping", "city"], "code": "missing", "params": {}}
```

Arrays of arrays aren't supported. For free-form data, take `JSON::Any` and check it yourself.

## Rules

A `rule` checks what a single field can't express. Name the fields it needs, and the block gets their values, then `errors`:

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

- A rule runs only if its fields passed their own checks, so you never see a half-checked value.
- `errors.add(field, code, params)` blames a field. `errors.base(code)` blames the whole input.
- `errors.present?(:field)` says whether a field was sent.
- You choose the codes. Submitted values are never repeated in the response, so a rule can check a password.
- An exception in a rule is a bug, not a validation error, and is reported as one.

### Rules that need data

A contract is a class, so it can take arguments. Pass `validate` an instance:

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

```crystal
input = validate(CreateTransferContract.new(account.limit))
```

## Fields you didn't declare

They're dropped, and don't appear in `input`. To refuse them with `unexpected_key`:

```crystal
input = validate(CreatePostContract, strict: true)
```

An object inside the input always refuses unknown fields. A contract passed as an instance uses its own `unknown_keys` setting.

## Error responses

Each error has four parts:

| | |
| --- | --- |
| `source` | `request` for a contract. `json`, `form` or `body` when the body can't be read, `file` for an [upload](/guide/uploads), `cursor` for a [cursor](/guide/pagination#pages-by-cursor), `headers` for a cross-site [session](/guide/cookies#session) request |
| `path` | Where: field names and array indexes. `[]` means the whole input |
| `code` | What went wrong, for a program to read |
| `params` | Details, such as `{"num": 1}` for a limit or `{"list": "newest, oldest"}` for `allowed_values` |

| Status | When | Codes |
| --- | --- | --- |
| `422` | The input breaks the contract | `missing`, `invalid_type`, `null_not_allowed`, `multiple_values`, `unexpected_key`, and those of constraints and rules |
| `422` | The JSON body isn't an object, or a cursor can't be read | `expected_object`, `invalid_cursor` |
| `400` | The body can't be parsed | `invalid_json`, `invalid_multipart` |
| `413` | The body is too large | `body_too_large`, `too_many_files`, `too_many_fields` |
| `415` | The `Content-Type` isn't supported | `unsupported_media_type` |
| `403` | A cross-site request uses `session` | `cross_site_request` |

A body that can't be read is reported alone. Contract errors come all together.

### Change the error body

Override `render_validation_errors` in your base action:

```crystal [src/actions/base_action.cr]
abstract class Blog::BaseAction < ::BaseAction
  protected def render_validation_errors(issues : Array(Runcobo::Validation::Issue), *, status_code : Int32) : HTTP::Server::Context
    render_json({
      error:   "invalid_request",
      details: issues.map { |issue| {field: issue.path.join("."), code: issue.code} },
    }, status_code: status_code)
  end
end
```

To add a message in the reader's language, see [Translate validation errors](/guide/i18n#translate-validation-errors).

::: details Match the rules of an API you're replacing
`validate` reads its input from `contract_input`, and turns errors into issues with `validation_issues`. Override them when existing clients expect other rules:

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

A `RequestValidation::Input`, which is a `Hash(String, JSON::Any)`, is checked by the rules for JSON.
:::
