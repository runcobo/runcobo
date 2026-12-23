class Posts::DeletePostContract < RequestValidation::Contract
  schema do
    required :id, Int64
  end
end
