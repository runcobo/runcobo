require "../../../src/runcobo"

class ExtensionKey < BaseAction
  get "/x"

  call do
    render_plain "x"
  end

  openapi do
    ext({"apifox-mock" => 1})
  end
end
