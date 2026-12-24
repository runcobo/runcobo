require "../../../src/runcobo"

class FixtureGroup < BaseAction
  get "/items", :list_items do
    render_plain "ok"
  end
end

class FixtureGroup::ShowItem < FixtureGroup
  get "/items/:id"
end
