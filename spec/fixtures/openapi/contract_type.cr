require "../../../src/runcobo"

class ContractType < RequestValidation::Contract
  schema do
    required :title, String
  end

  openapi do
    field :title, String, desc: "Title"
  end
end
