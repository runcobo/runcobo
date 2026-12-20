require "./spec_helper"

private COOKIE_SECRET = "s" * 32

private def cookie_context(cookie : String? = nil, *, https = false) : HTTP::Server::Context
  headers = HTTP::Headers.new
  headers["Cookie"] = cookie if cookie
  request = HTTP::Request.new("GET", "/", headers)
  request.runcobo_request_info = Runcobo::RequestInfo.new(request, secure: https)
  HTTP::Server::Context.new(request, HTTP::Server::Response.new(IO::Memory.new))
end

private def set_cookie_header(context : HTTP::Server::Context, name = "session") : String
  context.response.cookies[name].to_set_cookie_header
end

private def written_value(cookie : Runcobo::EncryptedCookie, value : String) : String
  context = cookie_context
  cookie.write(context, value)
  context.response.cookies[cookie.name].value
end

describe Runcobo::EncryptedCookie do
  session = Runcobo::EncryptedCookie.new("session", secret: COOKIE_SECRET, expires_in: 14.days)

  it "writes an encrypted, HttpOnly, SameSite=Lax cookie that lasts as long as its value" do
    context = cookie_context
    # A value long enough that random ciphertext cannot contain it by chance.
    session.write(context, "plain-session-value")
    header = set_cookie_header(context)
    header.should match(/\Asession=[A-Za-z0-9_.-]+; path=\/; max-age=1209600; HttpOnly; SameSite=Lax\z/)
    header.should_not contain("plain-session-value")
  end

  it "reads back the value it wrote" do
    token = written_value(session, "42")
    session.read?(cookie_context("session=#{token}")).should eq("42")
  end

  it "returns nil without a cookie, or for a forged or changed one" do
    session.read?(cookie_context).should be_nil
    session.read?(cookie_context("session=forged")).should be_nil
    token = written_value(session, "42")
    session.read?(cookie_context("session=#{token.sub(/^./) { |char| char == "A" ? "B" : "A" }}")).should be_nil
  end

  it "does not accept another cookie's value" do
    token = written_value(Runcobo::EncryptedCookie.new("admin", secret: COOKIE_SECRET), "42")
    session.read?(cookie_context("session=#{token}")).should be_nil
  end

  it "adds Secure over HTTPS" do
    context = cookie_context(https: true)
    session.write(context, "42")
    set_cookie_header(context).should contain("; Secure")
  end

  it "deletes the cookie with the path and domain it was written with" do
    scoped = Runcobo::EncryptedCookie.new("session", secret: COOKIE_SECRET, path: "/app", domain: "example.com", same_site: :strict)
    context = cookie_context
    scoped.delete(context)
    set_cookie_header(context).should eq("session=; domain=example.com; path=/app; max-age=0; HttpOnly; SameSite=Strict")
  end

  it "always marks SameSite=None cookies Secure" do
    cross_site = Runcobo::EncryptedCookie.new("session", secret: COOKIE_SECRET, same_site: :none)
    context = cookie_context
    cross_site.write(context, "42")
    set_cookie_header(context).should contain("; Secure; HttpOnly; SameSite=None")
  end

  it "makes a browser-session cookie without expires_in" do
    browser_session = Runcobo::EncryptedCookie.new("session", secret: COOKIE_SECRET)
    context = cookie_context
    browser_session.write(context, "42")
    set_cookie_header(context).should_not contain("max-age")
    browser_session.read?(cookie_context("session=#{context.response.cookies["session"].value}")).should eq("42")
  end

  it "reads cookies written with an old secret" do
    token = written_value(Runcobo::EncryptedCookie.new("session", secret: "o" * 32), "42")
    rotated = Runcobo::EncryptedCookie.new("session", secret: COOKIE_SECRET, old_secrets: ["o" * 32])
    rotated.read?(cookie_context("session=#{token}")).should eq("42")
  end

  it "refuses to write a cookie browsers would drop" do
    expect_raises(ArgumentError, /browsers drop cookies over 4096/) { session.write(cookie_context, "x" * 4000) }
  end

  it "rejects invalid names, short secrets and non-positive lifetimes" do
    expect_raises(ArgumentError, /Invalid cookie/) { Runcobo::EncryptedCookie.new("bad name", secret: COOKIE_SECRET) }
    expect_raises(ArgumentError, /Invalid cookie/) { Runcobo::EncryptedCookie.new("", secret: COOKIE_SECRET) }
    expect_raises(ArgumentError, /at least 32 bytes/) { Runcobo::EncryptedCookie.new("session", secret: "short") }
    expect_raises(ArgumentError, /expires_in/) { Runcobo::EncryptedCookie.new("session", secret: COOKIE_SECRET, expires_in: Time::Span.zero) }
  end
end
