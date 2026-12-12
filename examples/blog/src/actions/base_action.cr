abstract class Blog::BaseAction < ::BaseAction
  before set_locale

  protected def store : Blog::Store::Queries
    context.blog_store
  end

  # Every request starts in the default locale; pick the reader's from the
  # Accept-Language header.
  private def set_locale
    I18n.locale = request.preferred_locale(I18n.available_locales, default: I18n.default_locale)
    context.response.headers["Content-Language"] = I18n.locale
    context.response.headers.add("Vary", "Accept-Language")
  end

  private def not_found(resource : String)
    render_json({error: "#{resource}_not_found"}, status_code: 404)
  end
end
