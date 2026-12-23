json.id post[:id]
json.title post[:title]
json.review_score 1

openapi do
  field :id, Int64
  field :title, String, desc: "Title", eg: "First post"
end
