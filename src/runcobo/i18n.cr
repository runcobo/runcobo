require "rosetta"

module Runcobo
  # Declares the application's locales and loads its translation files. Call
  # it once, in `src/app.cr`; `cobo init` writes the call for you.
  #
  # ```
  # Runcobo.i18n(default: :en)
  # Runcobo.i18n(default: :en, available: [:en, :"zh-CN", :"zh-TW"], fallbacks: {"zh-TW": "zh-CN"})
  # ```
  #
  # - `default`: the locale every request starts with.
  # - `available`: the supported locales; only `default` if omitted.
  # - `path`: the directory of translation files, relative to where the
  #   compiler runs.
  # - `fallbacks`: which locale to use when one is missing a translation.
  # - `plural_rules`: custom plural rules, by locale (see the i18n guide).
  #
  # Translations are checked when the application compiles: a missing key, a
  # key missing from one locale, or a missing interpolation argument is a
  # compile error. Declare everything here: writing Rosetta's own annotations
  # (`@[Rosetta::DefaultLocale]` and the like) is a compile error, because
  # Rosetta reads them while it loads the files.
  macro i18n(default, available = nil, path = "config/locales", fallbacks = nil, plural_rules = nil)
    {% if ::Runcobo.has_constant?("I18N_DECLARED") %}
      {% default.raise "Runcobo.i18n can be called only once" %}
    {% end %}
    {% pattern = /\A[a-z]{2,3}(-[A-Za-z0-9]{2,8})*\z/ %}
    {% unless default.is_a?(SymbolLiteral) || default.is_a?(StringLiteral) %}
      {% default.raise "Runcobo.i18n: default must be a locale such as :en or :\"zh-CN\"" %}
    {% end %}
    {% default_name = default.id.stringify %}
    {% unless default_name =~ pattern %}
      {% default.raise "Runcobo.i18n: default #{default} is not a locale such as :en or :\"zh-CN\"" %}
    {% end %}
    {% available = available || [default] %}
    {% unless available.is_a?(ArrayLiteral) && !available.empty? %}
      {% available.raise "Runcobo.i18n: available must be a non-empty list of locales, such as [:en, :\"zh-CN\"]" %}
    {% end %}
    {% names = [] of StringLiteral %}
    {% for locale in available %}
      {% unless (locale.is_a?(SymbolLiteral) || locale.is_a?(StringLiteral)) && locale.id.stringify =~ pattern %}
        {% locale.raise "Runcobo.i18n: #{locale} in available is not a locale such as :en or :\"zh-CN\"" %}
      {% end %}
      {% if names.includes?(locale.id.stringify) %}
        {% locale.raise "Runcobo.i18n: #{locale} appears twice in available" %}
      {% end %}
      {% names << locale.id.stringify %}
    {% end %}
    {% unless names.includes?(default_name) %}
      {% default.raise "Runcobo.i18n: default #{default} must be one of available (#{names.join(", ").id})" %}
    {% end %}
    {% unless path.is_a?(StringLiteral) %}
      {% path.raise "Runcobo.i18n: path must be a string literal" %}
    {% end %}
    {% if fallbacks %}
      {% unless fallbacks.is_a?(NamedTupleLiteral) || fallbacks.is_a?(HashLiteral) %}
        {% fallbacks.raise "Runcobo.i18n: fallbacks must map a locale to another, such as {\"zh-TW\": \"zh-CN\"}" %}
      {% end %}
      {% for from, to in fallbacks %}
        {% unless names.includes?(from.id.stringify) && names.includes?(to.id.stringify) %}
          {% fallbacks.raise "Runcobo.i18n: fallback #{from.id} → #{to.id} must use locales from available (#{names.join(", ").id})" %}
        {% end %}
      {% end %}
    {% end %}
    {% if plural_rules %}
      {% unless plural_rules.is_a?(NamedTupleLiteral) || plural_rules.is_a?(HashLiteral) %}
        {% plural_rules.raise "Runcobo.i18n: plural_rules must map a locale to a rule, such as {\"xx\": MyRule}" %}
      {% end %}
      {% for locale, _rule in plural_rules %}
        {% unless names.includes?(locale.id.stringify) %}
          {% plural_rules.raise "Runcobo.i18n: plural rule for #{locale.id} must use a locale from available (#{names.join(", ").id})" %}
        {% end %}
      {% end %}
    {% end %}
    {% for name, expected in ::Runcobo::I18N_ROSETTA_ANNOTATIONS %}
      {% if ::Rosetta.annotations(parse_type("::Rosetta::#{name.id}").resolve).size != expected %}
        {% default.raise "Runcobo.i18n: declare locales, fallbacks and plural rules with Runcobo.i18n's arguments, not with @[Rosetta::#{name.id}]" %}
      {% end %}
    {% end %}

    @[::Rosetta::DefaultLocale({{default}})]
    @[::Rosetta::AvailableLocales({{available.splat}})]
    {% if fallbacks %}@[::Rosetta::FallbackRules({{fallbacks}})]{% end %}
    {% if plural_rules %}@[::Rosetta::PluralizationRules({{plural_rules}})]{% end %}
    module ::Rosetta
    end

    ::Rosetta::Backend.load({{path}})

    # :nodoc:
    ::Runcobo::I18N_DECLARED = true

    macro finished
      \{% for name, expected in ::Runcobo::I18N_ROSETTA_ANNOTATIONS %}
        \{% added = {DefaultLocale: 1, AvailableLocales: 1, FallbackRules: {% if fallbacks %}1{% else %}0{% end %}, PluralizationRules: {% if plural_rules %}1{% else %}0{% end %}} %}
        \{% if ::Rosetta.annotations(parse_type("::Rosetta::#{name.id}").resolve).size != expected + added[name] %}
          \{% raise "Runcobo.i18n: declare locales, fallbacks and plural rules with Runcobo.i18n's arguments, not with @[Rosetta::#{name.id}]" %}
        \{% end %}
      \{% end %}
    end
  end

  # :nodoc:
  # How many of each annotation Rosetta declares itself, before an application
  # adds its own through `Runcobo.i18n`.
  I18N_ROSETTA_ANNOTATIONS = {DefaultLocale: 1, AvailableLocales: 1, FallbackRules: 0, PluralizationRules: 1}
end

# Translations and localization, declared with `Runcobo.i18n`. Every request
# starts in the default locale; set `I18n.locale` in a `before` filter to
# choose another, for example from `request.preferred_locale`.
#
# ```
# I18n.t("posts.title")                    # => "Post"
# I18n.t("posts.comments", count: 3)       # => "3 comments"
# I18n.t("users.welcome", name: user.name) # => "Welcome, Ada"
# I18n.l_date(post.published_on, :short)
# ```
#
# Keys and formats are checked when the application compiles.
module I18n
  # :nodoc:
  macro __check_declared(node)
    {% unless ::Rosetta.has_constant?("Locales") %}
      {% node.raise "I18n needs the locales declared first: add Runcobo.i18n(default: :en) to src/app.cr" %}
    {% end %}
  end

  # Translates `key`, a full key written as a string literal, with its
  # interpolation arguments; `count:` picks the plural form.
  macro t(key, **args)
    {% unless key.is_a?(StringLiteral) %}
      {% key.raise "I18n.t needs a full key written as a string literal, such as I18n.t(\"posts.title\"). For keys known only at run time, map each value to a full key with a case." %}
    {% end %}
    {% if key.starts_with?(".") %}
      {% key.raise "I18n.t doesn't support relative keys like #{key}; write the full key, such as I18n.t(\"posts.title\")" %}
    {% end %}
    ::I18n.__check_declared({{key}})
    ::Rosetta.find({{key}}).t({{args.double_splat}})
  end

  # Formats a date (a `Time`) with a date format of the current locale.
  macro l_date(value, format = :default)
    {% unless format.is_a?(SymbolLiteral) %}
      {% format.raise "I18n.l_date: the format must be a symbol, such as :short" %}
    {% end %}
    ::I18n.__check_declared({{format}})
    ::Rosetta::LocalizedTime.new(::Rosetta.find("rosetta_localization.date.formats.{{format.id}}")).l({{value}})
  end

  # Formats a time with a time format of the current locale.
  macro l_time(value, format = :default)
    {% unless format.is_a?(SymbolLiteral) %}
      {% format.raise "I18n.l_time: the format must be a symbol, such as :short" %}
    {% end %}
    ::I18n.__check_declared({{format}})
    ::Rosetta::LocalizedTime.new(::Rosetta.find("rosetta_localization.time.formats.{{format.id}}")).l({{value}})
  end

  # Formats a number with a number format of the current locale.
  macro l_number(value, format = :default)
    {% unless format.is_a?(SymbolLiteral) %}
      {% format.raise "I18n.l_number: the format must be a symbol, such as :default" %}
    {% end %}
    {% prefix = "rosetta_localization.number.formats.#{format.id}" %}
    ::I18n.__check_declared({{format}})
    ::Rosetta::LocalizedNumber.new(
      separator: ::Rosetta.find({{"#{prefix.id}.separator"}}).to_s,
      delimiter: ::Rosetta.find({{"#{prefix.id}.delimiter"}}).to_s,
      decimal_places: ::Rosetta.find({{"#{prefix.id}.decimal_places"}}).to_s.to_i,
      group: ::Rosetta.find({{"#{prefix.id}.group"}}).to_s.to_i,
      only_significant: ::Rosetta.find({{"#{prefix.id}.only_significant"}}).to_s == "true"
    ).l({{value}})
  end

  # The current fiber's locale; the default locale until it's set.
  def self.locale : String
    ::Rosetta.locale
  end

  # Sets the current fiber's locale. A locale that isn't available falls back
  # to the default locale.
  def self.locale=(locale : String | Symbol)
    ::Rosetta.locale = locale
  end

  # Uses `locale` while the block runs, then restores the previous locale.
  def self.with_locale(locale : String | Symbol, &)
    ::Rosetta.with_locale(locale) { yield }
  end

  # The locale every request starts with, declared with `Runcobo.i18n`.
  def self.default_locale : String
    ::Rosetta.default_locale
  end

  # The locales declared with `Runcobo.i18n`.
  def self.available_locales : Array(String)
    ::Rosetta.available_locales
  end

  # Describes how long ago `from` was, such as "3 minutes".
  def self.time_ago_in_words(from : Time) : String
    ::Rosetta.time_ago_in_words(from)
  end

  # Describes how far in the future `to` is.
  def self.time_from_now_in_words(to : Time) : String
    ::Rosetta.time_from_now_in_words(to)
  end

  # Describes the time between `from` and `to`.
  def self.distance_of_time_in_words(from : Time, to : Time) : String
    ::Rosetta.distance_of_time_in_words(from, to)
  end
end
