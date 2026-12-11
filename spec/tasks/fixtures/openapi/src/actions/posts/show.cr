class Posts::Show < BaseAction
  get "/posts/:id/raw"

  call do
    render_plain "x"
  end

  openapi do
    response 200, file: "application/pdf"
    response 302, redirect: true, desc: "Moved"
    hidden
  end
end
