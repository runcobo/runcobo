require "./app"

# Sample data for development, run by `bin/cobo db seed` and `bin/cobo dev`.
Blog::Store.open(ENV["DATABASE_URL"]) do |store|
  if store.count_posts.total.zero?
    welcome = store.create_post(title: "Welcome to the blog", body: "This post was created by src/seed.cr.")
    store.create_comment?(post_id: welcome.id, author: "Ada", body: "First!")
    store.create_post(title: "Second post", body: "Runcobo checks routes, input and templates at compile time.")
  end
end
