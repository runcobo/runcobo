
## OpenAPI

`config/openapi/openapi.yml` turns on documentation generated from the code. Code describes behavior; each `openapi do ... end` block describes the documentation and goes after the code it documents. Run `bin/cobo openapi` after changing an interface, and commit `swagger/`.

```crystal
# src/contracts/posts/create_post_contract.cr
class Posts::CreatePostContract < RequestValidation::Contract
  schema do
    required :title, String, filled: true, max_size: 100
    optional :status, String, allowed_values: ["draft", "published"]
    optional :dry_run, Bool
  end

  openapi do # no types here: they come from schema
    field :title, desc: "Title, unique per author", eg: "First post"
    field :status, desc: "Post status", eg: "published", enum: {draft: "Draft", published: "Published"}
    field :dry_run, in: :query, desc: "Validate without saving", eg: false
  end
end
```

```crystal
# src/actions/posts.cr
abstract class Posts < BaseAction
  post "/posts", :create_post do
    input = validate(CreatePostContract)
    cover = uploads("cover").first? # call upload here, not in a helper: the document is checked against it
    render status_code: 201
  end

  openapi :create_post do # below its endpoint; in an action written as a class, openapi do
    summary "Create a post"
    file :cover, optional: true, desc: "Cover image", eg: "cover.png", content_types: ["image/png"]
    response 201, :create_post
    response 409, desc: "The author already has a post with this title" # error bodies come from error_response
  end
end
```

```crystal
# src/views/posts/create_post.jbuilder
json.id post.id
json.title post.title
json.review_score post.review_score # not declared below, so not documented
json.author do |json|
  json.partial! "users/partials/user", user: post.author
end

openapi do # top level, at the end; template fields need a type
  field :id, Int64
  field :title, String, desc: "Title", eg: "First post"
  field :cover_url, String, nullable: true, optional: true, desc: "Cover image URL"
  field :author, Object, desc: "Author" do
    partial "users/partials/user" # the partial's own openapi block describes it
  end
end
```

Options are `desc:`, `eg:`, `enum:` (a literal hash of values and meanings) and `ext:` (keys start with `x-`); never `description:`, `example:` or `values:`. Writing what a convention already gives is an error:

| Convention | Rule |
|---|---|
| Contract | `Posts::CreatePost` uses `Posts::CreatePostContract`; otherwise `request OtherContract` or `request nil` |
| Parameter location | route parameter → path; GET/HEAD/DELETE → query; POST/PUT/PATCH → body; otherwise `in:` |
| Default response | a template named after the action gives `response 200, :template` |
| Validation errors | actions with a contract get 422 |
| Tags | the parent modules: `V1::Posts::CreatePost` → `V1/Posts` |
| operationId | the class name: `Posts::CreatePost` → `posts.createPost` |
| Common fields | `id`, `created_at` and `updated_at` have built-in descriptions |

`bin/cobo openapi --explain posts.createPost` shows where each part of an operation comes from. `bin/cobo test` checks that responses match the declarations.
