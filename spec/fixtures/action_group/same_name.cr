require "../../../src/runcobo"

class FixtureGroup < BaseAction
  get "/items/:id", :show_item do
    render_plain "ok"
  end

  get "/things/:id", :show_item do
    render_plain "ok"
  end
end
