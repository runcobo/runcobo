require "../../../../src/runcobo"
Runcobo.i18n(default: :en, available: [:en, :"zh-CN"], path: "spec/fixtures/i18n/compile")

def run
  I18n.t("users.welcome", nam: "Ada")
end

run
