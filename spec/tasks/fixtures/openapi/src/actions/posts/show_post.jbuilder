json.id post[:id]
json.status post[:status]
json.created_at post[:created_at]
json.tags post[:tags]
json.cover_url post[:cover_url]
json.author do |json|
  json.partial! "users/partials/user", user: {name: "Tom"}
end
json.array!("comments", [1]) do |json, comment|
  json.partial! "users/partials/user", user: {name: "Ann"}
  json.body "hi"
end

openapi do
  field :id, Int64
  field :status, String, desc: "Post status", enum: {draft: "Draft", published: "Published"}
  field :created_at, Time
  field :tags, Array(String), eg: ["crystal"]
  field :cover_url, String, nullable: true, optional: true, desc: "Cover"
  field :author, Object, desc: "Author" do
    partial "users/partials/user"
  end
  field :comments, Array, desc: "Comments" do
    partial "users/partials/user"
    field :body, String, desc: "Body"
  end
end
