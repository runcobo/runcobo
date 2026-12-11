require "../../../src/runcobo"

class ResponseType < BaseAction
  get "/x"

  call do
    render_plain "x"
  end

  openapi do
    response 404, {error: String}
  end
end
