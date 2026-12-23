# locals: user
json.name user[:name]

openapi do
  field :name, String, desc: "Nickname", eg: "Tom"
end
