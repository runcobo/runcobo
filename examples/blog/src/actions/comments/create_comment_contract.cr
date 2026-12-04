class Comments::CreateCommentContract < RequestValidation::Contract
  schema do
    required :post_id, Int64 # from the path
    required :author, String, filled: true, strip: true, max_size: 100
    required :body, String, filled: true, max_size: 2_000
  end
end
