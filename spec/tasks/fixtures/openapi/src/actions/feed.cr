class Feed < BaseAction
  get "/feed"

  call do
    render_plain "x"
  end

  openapi do
    response 200, stream: "text/event-stream"
  end
end
