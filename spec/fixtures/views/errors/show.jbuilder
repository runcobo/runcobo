json.error "not_found"

openapi do
  field :error, String, desc: "Error code", enum: {not_found: "Missing"}
end
