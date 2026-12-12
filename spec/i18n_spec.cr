require "./spec_helper"

private def compile_i18n_program(name : String)
  diagnostics = IO::Memory.new
  status = Process.run("crystal", ["build", "--no-codegen", "--no-color", File.join(__DIR__, "fixtures", "i18n", "programs", name)],
    output: diagnostics, error: diagnostics)
  {status, diagnostics.to_s}
end

describe I18n do
  around_each do |example|
    I18n.with_locale(I18n.default_locale) { example.run }
  end

  it "translates full keys in the current locale" do
    I18n.t("posts.title").should eq("Post")
    I18n.locale = "zh-CN"
    I18n.t("posts.title").should eq("文章")
  end

  it "interpolates arguments" do
    I18n.t("users.welcome", name: "Ada").should eq("Welcome, Ada")
    I18n.with_locale("zh-CN") { I18n.t("users.welcome", name: "Ada").should eq("欢迎，Ada") }
  end

  it "picks plural forms by the locale's rule, with zero first" do
    [0, 1, 3].map { |count| I18n.t("posts.comments", count: count) }.should eq(["No comments yet", "1 comment", "3 comments"])
    I18n.with_locale("zh-CN") do
      [0, 1, 3].map { |count| I18n.t("posts.comments", count: count) }.should eq(["还没有评论", "1 条评论", "3 条评论"])
    end
  end

  it "falls back to the declared locale for missing translations" do
    I18n.with_locale("zh-TW") do
      I18n.t("posts.title").should eq("文章（繁體）")
      I18n.t("users.welcome", name: "Ada").should eq("欢迎，Ada")
    end
  end

  it "falls back to the default locale for unavailable locales" do
    I18n.locale = "ja"
    I18n.locale.should eq("en")
    I18n.locale = :"zh-CN"
    I18n.locale.should eq("zh-CN")
  end

  it "restores the locale after with_locale, also when the block raises" do
    I18n.locale = "zh-CN"
    I18n.with_locale("en") { I18n.t("posts.title") }.should eq("Post")
    I18n.locale.should eq("zh-CN")
    expect_raises(Exception, "boom") { I18n.with_locale("en") { raise "boom" } }
    I18n.locale.should eq("zh-CN")
  end

  it "keeps the locale per fiber" do
    I18n.locale = "zh-CN"
    seen = Channel(String).new
    spawn { seen.send(I18n.locale) }
    seen.receive.should eq("en")
    I18n.locale.should eq("zh-CN")
  end

  it "exposes the declared locales" do
    I18n.default_locale.should eq("en")
    I18n.available_locales.should eq(["en", "zh-CN", "zh-TW"])
  end

  it "localizes dates, times and numbers" do
    time = Time.utc(2026, 12, 13, 9, 5)
    I18n.l_date(time).should eq("2026-12-13")
    I18n.l_date(time, :long).should eq("December 13, 2026")
    I18n.l_time(time, :short).should eq("13 Dec 09:05")
    I18n.l_number(1234567.891).should eq("1,234,567.89")
    I18n.with_locale("zh-CN") { I18n.l_date(time, :short).should eq("十二月 13") }
  end

  it "describes time distances" do
    I18n.time_ago_in_words(Time.utc - 3.minutes).should eq("3 minutes")
    I18n.with_locale("zh-CN") { I18n.time_from_now_in_words(Time.utc + 2.hours + 1.second).should eq("2 小时") }
  end
end

describe "Runcobo.i18n and I18n compile-time checks" do
  it "compiles correct translations" do
    status, diagnostics = compile_i18n_program("valid.cr")
    status.success?.should be_true, diagnostics
  end

  it "supports custom plural rules" do
    output = IO::Memory.new
    status = Process.run("crystal", ["run", "--no-color", File.join(__DIR__, "fixtures", "i18n", "programs", "custom_plural.cr")],
      output: output, error: output)
    status.success?.should be_true, output.to_s
    output.to_s.should contain("one apple / a pair of apples / 3 apples")
  end

  {
    "missing_key.cr"           => %(Missing translation for "posts.nope" in all locales),
    "missing_argument.cr"      => "wrong number of arguments",
    "wrong_argument.cr"        => "no overload matches",
    "relative_key.cr"          => %(I18n.t doesn't support relative keys like ".title"),
    "dynamic_key.cr"           => "I18n.t needs a full key written as a string literal",
    "not_declared.cr"          => "I18n needs the locales declared first: add Runcobo.i18n(default: :en) to src/app.cr",
    "called_twice.cr"          => "Runcobo.i18n can be called only once",
    "empty_default.cr"         => %(Runcobo.i18n: default :"" is not a locale),
    "default_not_available.cr" => "Runcobo.i18n: default :fr must be one of available (en, zh-CN)",
    "underscore_locale.cr"     => "Runcobo.i18n: :zh_CN in available is not a locale",
    "bad_fallback.cr"          => "Runcobo.i18n: fallback zh-CN → fr must use locales from available",
    "annotation_before.cr"     => "not with @[Rosetta::DefaultLocale]",
    "annotation_after.cr"      => "not with @[Rosetta::FallbackRules]",
    "format_not_symbol.cr"     => "I18n.l_date: the format must be a symbol",
  }.each do |program, message|
    it "rejects #{program}" do
      status, diagnostics = compile_i18n_program(program)
      status.success?.should be_false
      diagnostics.should contain(message)
    end
  end
end
