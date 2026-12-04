class Home::ShowHome < Blog::BaseAction
  get "/"

  call do
    posts = store.list_recent_posts_with_comment_counts(row_limit: 20)
    render engine: :water, layout: "application"
  end
end
