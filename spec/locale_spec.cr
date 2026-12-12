require "./spec_helper"

private def preferred(header : String?, available = ["en", "zh-CN"], default = "en") : String
  headers = HTTP::Headers.new
  headers["Accept-Language"] = header if header
  HTTP::Request.new("GET", "/", headers).preferred_locale(available, default: default)
end

describe "HTTP::Request#preferred_locale" do
  it "picks the highest-quality supported locale" do
    preferred("zh-CN,zh;q=0.9,en;q=0.8").should eq("zh-CN")
    preferred("en;q=0.5,zh-CN;q=0.9").should eq("zh-CN")
    preferred("fr,en;q=0.8,zh-CN;q=0.7").should eq("en")
  end

  it "returns the default without a header or a match" do
    preferred(nil).should eq("en")
    preferred("").should eq("en")
    preferred("ja,ko;q=0.5").should eq("en")
    preferred("ja", default: "zh-CN").should eq("zh-CN")
  end

  it "matches shorter prefixes of a tag" do
    preferred("en-US,en;q=0.9").should eq("en")
    preferred("en-GB").should eq("en")
    preferred("zh-Hant-TW", ["en", "zh-Hant"]).should eq("zh-Hant")
    preferred("de-CH-x-private", ["de"]).should eq("de")
  end

  it "matches a bare language to the first locale of that language" do
    preferred("zh").should eq("zh-CN")
    preferred("zh", ["en", "zh-TW", "zh-CN"]).should eq("zh-TW")
  end

  it "does not match another region of the same language" do
    preferred("zh-TW").should eq("en")
    preferred("zh-TW,zh;q=0.5").should eq("zh-CN")
  end

  it "ignores case and answers with the application's spelling" do
    preferred("ZH-cn").should eq("zh-CN")
    preferred("en", ["EN"], default: "EN").should eq("EN")
  end

  it "keeps the header's order for equal qualities" do
    preferred("en,zh-CN").should eq("en")
    preferred("zh-CN,en").should eq("zh-CN")
  end

  it "treats * as any locale" do
    preferred("*").should eq("en")
    preferred("ja,*;q=0.5", default: "zh-CN").should eq("zh-CN")
  end

  it "skips ranges with q=0 and malformed ranges" do
    preferred("zh-CN;q=0,en;q=0.1", default: "en").should eq("en")
    preferred("zh-CN;q=0", default: "en").should eq("en")
    preferred("zh-CN;q=2,en;q=0.1").should eq("en")
    preferred("zh-CN;q=abc,en").should eq("en")
    preferred("zh_CN,en").should eq("en")
    preferred("../../etc,en").should eq("en")
    preferred(" , ;q=1, zh-CN ").should eq("zh-CN")
  end

  it "reads every Accept-Language header line" do
    headers = HTTP::Headers.new
    headers.add("Accept-Language", "ja")
    headers.add("Accept-Language", "zh-CN;q=0.5")
    HTTP::Request.new("GET", "/", headers).preferred_locale(["en", "zh-CN"], default: "en").should eq("zh-CN")
  end

  it "reads only the start of a huge header" do
    huge = (["ja"] * 40 + ["zh-CN"]).join(',')
    preferred(huge).should eq("en")
    long = "ja;q=0.1," + ("x" * 2000) + ",zh-CN"
    preferred(long).should eq("en")
    Runcobo::Locale.ranges((["ja"] * 100).join(',')).size.should eq(Runcobo::Locale::MAX_RANGES)
  end
end
