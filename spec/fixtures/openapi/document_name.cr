require "../../../src/runcobo"

class DocumentName < Runcobo::Action
  get "/documents"

  call do
    render_plain "x"
  end

  openapi do
    document "admin"
  end
end
