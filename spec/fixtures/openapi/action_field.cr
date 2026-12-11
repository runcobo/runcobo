require "../../../src/runcobo"

class ActionField < Runcobo::Action
  get "/fields"

  call do
    render_plain "x"
  end

  openapi do
    field :title, desc: "Title"
  end
end
