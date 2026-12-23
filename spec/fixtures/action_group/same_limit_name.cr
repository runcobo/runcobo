require "../../../src/runcobo"

abstract class FixtureGroup < BaseAction
  rate_limit to: 100, within: 1.minute

  get "/items/:id", :show_item, rate_limit: {to: 1, within: 1.minute} do
    render_plain "ok"
  end
end
