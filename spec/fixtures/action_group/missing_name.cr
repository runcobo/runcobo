require "../../../src/runcobo"

abstract class FixtureGroup < BaseAction
  get "/items/:id" do
    render
  end
end
