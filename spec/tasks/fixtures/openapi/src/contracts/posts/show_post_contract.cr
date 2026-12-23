class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64, gt: 0
    optional :fields, Array(String)
  end
end
