json.name request.query_params["broken"]? ? 1 : "Tom"
openapi do
  partial "users/partials/user"
end
