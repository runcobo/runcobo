require "../../../src/runcobo"

class FixtureGroup < BaseAction
  get "/items"

  get "/items/all", :list_items do
    render_plain "ok"
  end
end
