require "../../../../src/runcobo"
Runcobo.i18n(default: :en, available: [:en, :"zh-CN"], path: "spec/fixtures/i18n/compile")
@[Rosetta::FallbackRules({"zh-CN": "en"})]
module Rosetta
end
