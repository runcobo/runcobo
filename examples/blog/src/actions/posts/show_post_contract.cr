class Posts::ShowPostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
