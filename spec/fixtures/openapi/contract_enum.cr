require "../../../src/runcobo"

STATUSES = {draft: "Draft"}

class ContractEnum < RequestValidation::Contract
  schema do
    required :status, String, allowed_values: ["draft"]
  end

  openapi do
    field :status, enum: STATUSES
  end
end
