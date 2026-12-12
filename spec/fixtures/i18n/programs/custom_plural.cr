require "../../../../src/runcobo"

@[Rosetta::Pluralization::CategoryTags(:one, :two, :other)]
struct DualRule < Rosetta::Pluralization::Rule
  def apply(count : Rosetta::CountArg) : Symbol
    case count
    when 1 then :one
    when 2 then :two
    else        :other
    end
  end
end

Runcobo.i18n(default: :en, available: [:en, :xx], path: "spec/fixtures/i18n/plural", plural_rules: {"xx": DualRule})
I18n.locale = "xx"
puts [1, 2, 3].map { |count| I18n.t("apples", count: count) }.join(" / ")
