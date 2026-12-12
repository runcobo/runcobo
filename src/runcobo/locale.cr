module Runcobo
  # :nodoc:
  #
  # Picks the best of an application's locales for an `Accept-Language`
  # header. Use it through `HTTP::Request#preferred_locale`.
  module Locale
    # Only this much of the header is read, so a huge header can't slow a
    # request down.
    MAX_HEADER_BYTES = 1024
    MAX_RANGES       =   32

    private TAG = /\A(?:\*|[A-Za-z]{1,8}(?:-[A-Za-z0-9]{1,8})*)\z/
    private Q   = /\A(?:0(?:\.\d{0,3})?|1(?:\.0{0,3})?)\z/

    # The locale in `available` that best matches `header`, spelled as it is in
    # `available`, or `default` when none does.
    #
    # Language ranges are tried by quality, highest first; ranges with `q=0`
    # and malformed ones are skipped. Each range is matched with RFC 4647
    # lookup: the whole tag, then shorter prefixes (`zh-Hant-TW`, `zh-Hant`,
    # `zh`), ignoring case. A range that is only a language (`zh`), as the
    # client sent it, also matches the first available locale of that
    # language (`zh-CN`); a prefix shortened from a longer tag does not, so
    # `zh-TW` never matches `zh-CN`. `*` means any locale: `default`.
    def self.negotiate(header : String?, available : Enumerable(String), *, default : String) : String
      return default unless header
      ranges(header).each do |range|
        return default if range == "*"
        if locale = lookup(range, available)
          return locale
        end
        unless range.includes?('-')
          if locale = available.find { |candidate| primary_language(candidate).compare(range, case_insensitive: true).zero? }
            return locale
          end
        end
      end
      default
    end

    # Language ranges with a positive quality, highest quality first. Ranges
    # of equal quality keep their order in the header.
    def self.ranges(header : String) : Array(String)
      text = header.bytesize > MAX_HEADER_BYTES ? header.byte_slice(0, MAX_HEADER_BYTES) : header
      parsed = [] of {String, Float64, Int32}
      text.split(',').first(MAX_RANGES).each_with_index do |item, index|
        parts = item.split(';')
        range = parts.shift.strip
        next unless range.matches?(TAG)
        quality = 1.0
        valid = true
        parts.each do |parameter|
          name, _, value = parameter.strip.partition('=')
          next unless name.compare("q", case_insensitive: true).zero?
          value = value.strip
          if value.matches?(Q)
            quality = value.to_f
          else
            valid = false
          end
        end
        parsed << {range, quality, index} if valid && quality > 0
      end
      parsed.sort_by! { |(_, quality, index)| {-quality, index} }.map(&.[0])
    end

    private def self.lookup(range : String, available : Enumerable(String)) : String?
      candidate = range
      loop do
        if locale = available.find { |locale| locale.compare(candidate, case_insensitive: true).zero? }
          return locale
        end
        cut = candidate.rindex('-')
        return unless cut
        candidate = candidate[0, cut]
        # A single-letter subtag can't stand at the end of a tag.
        if (last = candidate.rindex('-')) && candidate.size - last == 2
          candidate = candidate[0, last]
        end
      end
    end

    private def self.primary_language(locale : String) : String
      locale.partition('-')[0]
    end
  end
end
