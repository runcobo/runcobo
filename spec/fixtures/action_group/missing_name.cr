require "../../../src/runcobo"

class FixtureGroup < BaseAction
  get "/items/:id" do
    render
  end
end
