require "../../../../src/runcobo"
@[Rosetta::DefaultLocale(:"zh-CN")]
module Rosetta
end

Runcobo.i18n(default: :en, available: [:en, :"zh-CN"], path: "spec/fixtures/i18n/compile")
