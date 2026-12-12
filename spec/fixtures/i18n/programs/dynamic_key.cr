require "../../../../src/runcobo"
Runcobo.i18n(default: :en, available: [:en, :"zh-CN"], path: "spec/fixtures/i18n/compile")

def run(key : String)
  I18n.t(key)
end

run("posts.title")
