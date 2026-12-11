require "../../../src/runcobo"

class ContractFile < RequestValidation::Contract
  schema do
    required :title, String
  end

  openapi do
    file :cover, desc: "Cover"
  end
end
