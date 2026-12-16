require "../../models/user"

class UserContract < RequestValidation::Contract
  schema do
    required :code, Int32
    required :name, String
  end
end

class Actions::Params::Json < BaseAction
  post "/params/json"

  property users : Array(User) = [] of User

  call do
    input = validate(UserContract)
    users << User.new(code: input.code, name: input.name)
    render "users/index", engine: :jbuilder, layout: "runcobo"
  end
end
