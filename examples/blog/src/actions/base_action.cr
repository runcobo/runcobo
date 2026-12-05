abstract class Blog::BaseAction < ::BaseAction
  protected def store : Blog::Store::Queries
    context.blog_store
  end

  private def not_found(resource : String)
    render_json({error: "#{resource}_not_found"}, status_code: 404)
  end
end
