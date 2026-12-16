require "./spec_helper"

class I18nLocaleSpec < BaseAction
  get "/i18n/locale"

  call do
    if locale = request.query_params["locale"]?
      I18n.locale = locale
    end
    render_plain "#{I18n.locale} #{I18n.t("posts.title")}"
  end
end

class I18nPreferredLocaleSpec < BaseAction
  get "/i18n/preferred"

  call do
    I18n.locale = request.preferred_locale(I18n.available_locales, default: I18n.default_locale)
    render_plain I18n.t("posts.title")
  end
end

class I18nJbuilderSpec < BaseAction
  get "/i18n/jbuilder"

  call do
    I18n.locale = "zh-CN"
    comments = 3
    published = Time.utc(2026, 12, 13)
    render "spec/fixtures/i18n/templates/post", engine: :jbuilder, dir: ""
  end
end

describe "the locale of each request" do
  it "starts every request in the default locale, also on a reused connection" do
    server = HTTP::Server.new([Runcobo::RouteHandler.new, Runcobo::RouteNotFoundHandler.new])
    address = server.bind_tcp("127.0.0.1", 0)
    spawn { server.listen }
    begin
      HTTP::Client.new(address.address, address.port) do |client|
        client.get("/i18n/locale?locale=zh-CN").body.should eq("zh-CN 文章")
        client.get("/i18n/locale").body.should eq("en Post")
        client.get("/i18n/locale?locale=zh-TW").body.should eq("zh-TW 文章（繁體）")
        client.get("/i18n/locale").body.should eq("en Post")
      end
    ensure
      server.close
    end
  end

  it "lets an action pick the locale from Accept-Language" do
    dispatch = ->(header : String?) do
      headers = HTTP::Headers.new
      headers["Accept-Language"] = header if header
      io = IO::Memory.new
      context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/i18n/preferred", headers), HTTP::Server::Response.new(io))
      Runcobo::RouteHandler.new.call(context)
      context.response.close
      HTTP::Client::Response.from_io(io.rewind).body
    end
    dispatch.call("zh-CN,zh;q=0.9,en;q=0.8").should eq("文章")
    dispatch.call("zh").should eq("文章")
    dispatch.call("ja").should eq("Post")
    dispatch.call(nil).should eq("Post")
  end

  it "translates in Jbuilder templates" do
    io = IO::Memory.new
    context = HTTP::Server::Context.new(HTTP::Request.new("GET", "/i18n/jbuilder"), HTTP::Server::Response.new(io))
    Runcobo::RouteHandler.new.call(context)
    context.response.close
    JSON.parse(HTTP::Client::Response.from_io(io.rewind).body).should eq(JSON.parse(%({"title":"文章","comments":"3 条评论","published":"2026-12-13"})))
  end
end
