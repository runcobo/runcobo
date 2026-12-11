require "../../../src/runcobo"

class UnknownDeclaration < BaseAction
  get "/x"

  call do
    render_plain "x"
  end

  openapi do
    description "x"
  end
end
