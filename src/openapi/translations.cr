require "yaml"
require "json"
require "./config"
require "./report"

module Runcobo::OpenAPI
  # A translatable text of the document: where it is, and its default-language source.
  struct TextEntry
    getter key : String
    getter source : String?
    # Enum values and their meanings, when the text belongs to an enum field.
    getter meanings : Hash(String, String)?

    def initialize(@key : String, @source : String?, @meanings : Hash(String, String)?)
    end
  end

  # One entry of config/openapi/locales/<locale>.yml.
  struct Translation
    getter source : String?
    getter text : String?
    getter meanings : Hash(String, String)?
    getter example : JSON::Any?

    def initialize(@source : String?, @text : String?, @meanings : Hash(String, String)?, @example : JSON::Any?)
    end

    def translated? : Bool
      !@text.to_s.empty?
    end
  end

  # Translations of the non-default locales, keyed by position: `CreatePost.title`,
  # `User.name`, `operations.posts.createPost`. Each entry keeps the source it
  # translates, so a changed source is reported as needing a new translation.
  module Translations
    alias Table = Hash(String, Translation)

    def self.path(locale : String) : String
      "#{Config::LOCALES_DIR}/#{locale}.yml"
    end

    def self.load(root : Path, config : Config) : Hash(String, Table)
      config.locales[1..].to_h { |locale| {locale, read(root / path(locale), path(locale))} }
    end

    def self.read(file : Path, name : String) : Table
      table = Table.new
      return table unless File.file?(file)
      data = JSON.parse(YAML.parse(File.read(file)).to_json)
      return table if data.raw.nil?
      entries = data.as_h? || raise Error.new("#{name} must be a mapping of positions to translations")
      entries.each do |key, value|
        fields = value.as_h? || raise Error.new("#{name}: #{key} needs source and text")
        fields.each_key do |field|
          raise Error.new("#{name}: #{key} has unknown key #{field}; use source, text, enum or eg") unless %w(source text enum eg).includes?(field)
        end
        meanings = fields["enum"]?.try(&.as_h?).try(&.to_h { |enum_value, meaning| {enum_value, meaning.as_s? || meaning.to_s} })
        table[key] = Translation.new(fields["source"]?.try(&.as_s?), fields["text"]?.try(&.as_s?), meanings, fields["eg"]?)
      end
      table
    rescue error : YAML::ParseException
      raise Error.new("#{name}: #{error.message}")
    end

    # Lists missing, outdated and unused translations of every locale.
    def self.check(report : Report, entries : Array(TextEntry), tables : Hash(String, Table)) : Nil
      keys = entries.map(&.key).to_set
      tables.each do |locale, table|
        file = path(locale)
        entries.each do |entry|
          translation = table[entry.key]?
          if translation.nil? || (entry.source && !translation.translated?) || missing_meanings?(entry, translation)
            report.list("translations missing in #{file} (cobo openapi --extract #{locale} adds them)", "#{entry.key}: #{entry.source.inspect}")
          elsif translation.source != entry.source
            report.list("translations whose source changed in #{file}", "#{entry.key}: was #{translation.source.inspect}, now #{entry.source.inspect}")
          end
        end
        table.each_key do |key|
          report.list("translations of positions that no longer exist in #{file}", key) unless keys.includes?(key)
        end
      end
    end

    # Appends entries for every position the locale doesn't translate yet. A source
    # already translated elsewhere in the file is filled in with that translation.
    def self.extract(root : Path, locale : String, entries : Array(TextEntry), table : Table) : Int32
      known = {} of String => String
      table.each_value do |translation|
        if (source = translation.source) && (text = translation.text) && !text.empty?
          known[source] ||= text
        end
      end
      lines = [] of String
      entries.each do |entry|
        next if table.has_key?(entry.key)
        fields = {} of String => JSON::Any
        fields["source"] = JSON::Any.new(entry.source)
        fields["text"] = JSON::Any.new(entry.source.try { |source| known[source]? } || "")
        if meanings = entry.meanings
          fields["enum"] = JSON::Any.new(meanings.to_h { |value, _| {value, JSON::Any.new("")} })
        end
        lines << "#{entry.key.to_json}: #{fields.to_json}"
      end
      return 0 if lines.empty?
      file = root / path(locale)
      Dir.mkdir_p(file.parent)
      prefix = File.file?(file) && !File.read(file).ends_with?('\n') && File.size(file) > 0 ? "\n" : ""
      File.open(file, "a") { |io| io.print(prefix + lines.join("\n") + "\n") }
      lines.size
    end

    private def self.missing_meanings?(entry : TextEntry, translation : Translation) : Bool
      meanings = entry.meanings || return false
      translated = translation.meanings || return true
      meanings.keys.any? { |value| translated[value]?.to_s.empty? }
    end
  end
end
