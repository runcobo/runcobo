abstract class Home < Blog::BaseAction
  get "/", :show_home do
    posts = store.list_recent_posts_with_comment_counts(row_limit: 20)
    render engine: :water, layout: "application"
  end
end
