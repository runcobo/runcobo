require "../../../src/runcobo"

class ContractRequired < RequestValidation::Contract
  schema do
    required :title, String
  end

  openapi do
    required :title, desc: "Title"
  end
end
