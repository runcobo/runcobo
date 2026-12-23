require "../../../src/runcobo"

abstract class FixtureGroup < BaseAction
  get "/items/:id", :show_item do
    render_plain "ok"
  end

  rate_limit to: 1, within: 1.minute
end
