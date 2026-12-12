require "../../../../src/runcobo"
Runcobo.i18n(default: :en, available: [:en, :"zh-CN"], path: "spec/fixtures/i18n/compile")

def run
  {I18n.t("posts.title"), I18n.t("posts.comments", count: 2), I18n.t("users.welcome", name: "Ada"),
   I18n.l_date(Time.utc, :short), I18n.l_time(Time.utc), I18n.l_number(1.5)}
end

puts I18n.t("posts.title")
run
