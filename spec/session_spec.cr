require "./spec_helper"

Runcobo.session secret: "k" * 32

class SessionSpecSignIn < BaseAction
  call do
    session.set :user_id, 42_i64
    session.set :admin, true
    session.set :locale, "zh-CN"
    render_json({ok: true})
  end
end

class SessionSpecShow < BaseAction
  call do
    render_json({
      user_id: session.get?(:user_id, Int64),
      admin:   session.get?(:admin, Bool),
      locale:  session.get?(:locale),
      wrong:   session.get?(:locale, Int64),
    })
  end
end

class SessionSpecSignOut < BaseAction
  call do
    session.clear
    render_json({ok: true})
  end
end

class SessionSpecUntouched < BaseAction
  call do
    render_json({ok: true})
  end
end

class CookieSpecAction < BaseAction
  call do
    cookies.set :theme, "dark", expires_in: 365.days
    cookies.encrypted.set :cart, "c-1"
    render_json({theme: cookies.get?(:theme), cart: cookies.encrypted.get?(:cart), missing: cookies.get?(:missing)})
  end
end

class CookieSpecClear < BaseAction
  call do
    cookies.clear
    render_json({ok: true})
  end
end

private def session_request(action, method = "GET", headers = HTTP::Headers.new) : HTTP::Client::Response
  output = IO::Memory.new
  context = HTTP::Server::Context.new(HTTP::Request.new(method, "/", headers), HTTP::Server::Response.new(output))
  action.new(context).call
  context.response.close
  HTTP::Client::Response.from_io(IO::Memory.new(output.to_s))
end

private def cookie_header(response : HTTP::Client::Response) : HTTP::Headers
  pairs = response.cookies.map { |cookie| "#{cookie.name}=#{cookie.value}" }
  HTTP::Headers{"Cookie" => pairs.join("; ")}
end

describe Runcobo::Session do
  it "keeps typed values in one encrypted cookie" do
    signed_in = session_request(SessionSpecSignIn, "POST", HTTP::Headers{"Sec-Fetch-Site" => "same-origin"})
    signed_in.cookies.map(&.name).should eq(["_session"])
    signed_in.cookies["_session"].value.should_not contain("zh-CN")
    signed_in.cookies["_session"].http_only.should be_true

    shown = session_request(SessionSpecShow, headers: cookie_header(signed_in))
    JSON.parse(shown.body).should eq(JSON.parse(%({"user_id":42,"admin":true,"locale":"zh-CN","wrong":null})))
    shown.cookies.should be_empty
  end

  it "deletes the cookie on clear" do
    signed_in = session_request(SessionSpecSignIn, "POST", HTTP::Headers{"Sec-Fetch-Site" => "same-origin"})
    headers = cookie_header(signed_in)
    headers["Sec-Fetch-Site"] = "same-origin"
    signed_out = session_request(SessionSpecSignOut, "POST", headers)
    signed_out.cookies["_session"].value.should eq("")
    signed_out.cookies["_session"].max_age.should eq(Time::Span.zero)
  end

  it "reads nothing and writes no cookie for actions that don't use it" do
    session_request(SessionSpecUntouched, "POST", HTTP::Headers{"Sec-Fetch-Site" => "cross-site", "Cookie" => "_session=x"}).tap do |response|
      response.status_code.should eq(200)
      response.headers["Set-Cookie"]?.should be_nil
    end
  end

  it "ignores a forged cookie" do
    response = session_request(SessionSpecShow, headers: HTTP::Headers{"Cookie" => "_session=forged"})
    JSON.parse(response.body)["user_id"].raw.should be_nil
  end

  it "answers a cross-site request that uses the session with a 403" do
    session_request(SessionSpecSignIn, "POST", HTTP::Headers{"Sec-Fetch-Site" => "cross-site"}).status_code.should eq(403)
    session_request(SessionSpecSignIn, "POST", HTTP::Headers{"Origin" => "https://evil.example", "Host" => "app.example"}).status_code.should eq(403)
  end

  it "allows same-site requests, same-host origins and clients that send neither header" do
    session_request(SessionSpecSignIn, "POST", HTTP::Headers{"Sec-Fetch-Site" => "same-site"}).status_code.should eq(200)
    session_request(SessionSpecSignIn, "POST", HTTP::Headers{"Origin" => "https://app.example", "Host" => "app.example"}).status_code.should eq(200)
    session_request(SessionSpecSignIn, "POST").status_code.should eq(200)
    session_request(SessionSpecShow, "GET", HTTP::Headers{"Sec-Fetch-Site" => "cross-site"}).status_code.should eq(200)
  end
end

describe Runcobo::Cookies do
  it "sets, reads and encrypts cookies" do
    response = session_request(CookieSpecAction)
    JSON.parse(response.body).should eq(JSON.parse(%({"theme":"dark","cart":"c-1","missing":null})))
    response.cookies["theme"].value.should eq("dark")
    response.cookies["theme"].max_age.should eq(365.days)
    response.cookies["cart"].value.should_not eq("c-1")
  end

  it "deletes every cookie the request sent on clear" do
    response = session_request(CookieSpecClear, headers: HTTP::Headers{"Cookie" => "theme=dark; _session=x"})
    response.cookies.map(&.name).sort.should eq(["_session", "theme"])
    response.cookies.all? { |cookie| cookie.max_age == Time::Span.zero }.should be_true
  end
end
