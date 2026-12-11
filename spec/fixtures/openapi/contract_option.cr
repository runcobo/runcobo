require "../../../src/runcobo"

class ContractOption < RequestValidation::Contract
  schema do
    required :title, String
  end

  openapi do
    field :title, description: "Title"
  end
end
