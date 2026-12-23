class Posts::UpdatePostContract < RequestValidation::Contract
  schema do
    required :id, Int64                                               # from the path
    optional :title, String, filled: true, strip: true, max_size: 200 # from the body
    optional :body, String, filled: true, max_size: 20_000
  end
end
