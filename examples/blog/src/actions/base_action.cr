require "crypto/subtle"

abstract class Blog::BaseAction < ::BaseAction
  before set_locale

  protected def store : Blog::Store::Queries
    context.blog_store
  end

  # Every request starts in the default locale; pick the reader's from the
  # Accept-Language header.
  private def set_locale
    I18n.locale = request.preferred_locale(I18n.available_locales, default: I18n.default_locale)
    response.headers["Content-Language"] = I18n.locale
    response.headers.add("Vary", "Accept-Language")
  end

  # For actions that change posts: `before: authenticate`. They require
  # `Authorization: Bearer <token>`, where the token is the BLOG_ADMIN_TOKEN
  # environment variable.
  private def authenticate
    expected = ENV["BLOG_ADMIN_TOKEN"]?
    given = request.headers["Authorization"]?.try(&.lchop?("Bearer "))
    # Fail closed when no token is configured, and compare in constant time.
    unless expected && !expected.empty? && given && Crypto::Subtle.constant_time_compare(given, expected)
      render_json({error: "unauthorized"}, status_code: 401)
      return byebye
    end
  end

  private def not_found(resource : String)
    render_json({error: "#{resource}_not_found"}, status_code: 404)
  end
end
