class Posts::CreatePostContract < RequestValidation::Contract
  class TagContract < RequestValidation::Contract
    schema do
      required :name, String, filled: true
    end

    openapi do
      field :name, desc: "Tag name", eg: "Crystal"
    end
  end

  schema do
    required :title, String, filled: true, max_size: 100
    optional :status, String, allowed_values: ["draft", "published"]
    optional :dry_run, Bool
    optional :score, Float64, gt: 0.0, lteq: 10.0, nullable: true
    optional :tags, Array(TagContract), max_size: 5
    optional :meta, JSON::Any
  end

  openapi do
    field :title, desc: "Title, unique per author", eg: "First post"
    field :status, desc: "Post status", eg: "published",
      enum: {draft: "Draft", published: "Published"}
    field :dry_run, in: :query, desc: "Validate without saving", eg: false
    field :meta, ext: {"x-apifox-mock" => "{}"}
  end
end
