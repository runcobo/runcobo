require "../../../src/runcobo"

abstract class FixtureGroup < BaseAction
  get "/items/:id", :show_item do
    render_plain "ok"
  end

  openapi :shwo_item do
    summary "Show an item"
  end
end
