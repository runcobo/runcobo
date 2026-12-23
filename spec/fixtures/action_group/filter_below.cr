require "../../../src/runcobo"

abstract class FixtureGroup < BaseAction
  get "/items/:id", :show_item do
    render_plain "ok"
  end

  before authenticate

  private def authenticate
    byebye
  end
end
