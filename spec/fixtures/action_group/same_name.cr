require "../../../src/runcobo"

abstract class FixtureGroup < BaseAction
  get "/items/:id", :show_item do
    render_plain "ok"
  end

  get "/things/:id", :show_item do
    render_plain "ok"
  end
end
