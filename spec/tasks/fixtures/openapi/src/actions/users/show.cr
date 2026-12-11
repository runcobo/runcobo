class Users::Show < BaseAction
  get "/users/:id"

  call do
    render
  end

  openapi do
    security nil
    request nil
  end
end
