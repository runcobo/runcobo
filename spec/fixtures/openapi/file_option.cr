require "../../../src/runcobo"

class FileOption < Runcobo::Action
  post "/files"

  call do
    render_plain "x"
  end

  openapi do
    file :cover, example: "cover.png"
  end
end
