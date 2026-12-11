class Uploads::Image < BaseAction
  put "/uploads/image"

  call do
    file = upload("file")
    photos = uploads("photos")
    render_empty status_code: 204
  end

  openapi do
    summary "Upload an image"
    file :file, desc: "Image"
    file :photos, Array, optional: true
    response 204
  end
end
