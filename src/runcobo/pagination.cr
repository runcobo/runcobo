require "base64"
require "json"
require "./validation"

module Runcobo
  # :nodoc:
  module PageSize
    # The page size for a request: `per_page` within 1..`max_per_page`, or
    # `default_per_page` when it's missing or not positive.
    def self.resolve(per_page : Int?, default_per_page : Int32, max_per_page : Int32) : Int32
      unless 0 < default_per_page <= max_per_page
        raise ArgumentError.new("default_per_page must be positive and no greater than max_per_page")
      end
      size = per_page || default_per_page
      (size <= 0 ? default_per_page : size.clamp(1, max_per_page)).to_i32
    end
  end

  # A pagination value shared by queries, in-memory lists and response templates.
  # Request parsing and validation remain the caller's responsibility.
  struct Pagination
    getter page : Int32
    getter per_page : Int32
    getter offset : Int64

    def initialize(page : Int? = nil, per_page : Int? = nil, *, default_per_page : Int32 = 20, max_per_page : Int32 = 100)
      @per_page = PageSize.resolve(per_page, default_per_page, max_per_page)
      @page = (page || 1).clamp(1, Int32::MAX).to_i32
      @offset = (@page.to_i64 - 1)*@per_page
    end

    def slice(items : Array(T)) : Array(T) forall T
      return [] of T if offset >= items.size
      items[offset.to_i32, per_page]
    end
  end

  # Cursor (keyset) pagination: each page starts after the last row of the
  # one before, by the values of the columns it's sorted on, so no `OFFSET`.
  #
  # ```
  # cursor = Runcobo::CursorPagination.new(input.cursor, input.per_page)
  # posts = store.list_posts(
  #   after_created_at: cursor.get?(:created_at, Time),
  #   after_id: cursor.get?(:id, Int64),
  #   row_limit: cursor.per_page)
  # next_cursor = cursor.next(posts) { |post| {created_at: post.created_at, id: post.id} }
  # ```
  #
  # The cursor is the Base64 of those values as JSON. A cursor that can't be
  # read, or lacks a value `get?` asks for, is a `422`.
  struct CursorPagination
    getter per_page : Int32
    @values : Hash(String, JSON::Any)?

    def initialize(cursor : String? = nil, per_page : Int? = nil, *, default_per_page : Int32 = 20, max_per_page : Int32 = 100)
      @per_page = PageSize.resolve(per_page, default_per_page, max_per_page)
      @values = cursor.nil? || cursor.empty? ? nil : decode(cursor)
    end

    # Whether a cursor was given, that is, this isn't the first page.
    def after? : Bool
      !@values.nil?
    end

    # The cursor's value for `key` as `type` (`String`, `Int32`, `Int64`,
    # `Float64`, `Bool` or `Time`); `nil` on the first page.
    def get?(key : String | Symbol, type : T.class) : T? forall T
      values = @values
      return nil unless values
      value = values[key.to_s]? || invalid
      {% if T == String %}
        value.as_s? || invalid
      {% elsif T == Int64 %}
        value.as_i64? || invalid
      {% elsif T == Int32 %}
        number = value.as_i64? || invalid
        Int32::MIN <= number <= Int32::MAX ? number.to_i32 : invalid
      {% elsif T == Float64 %}
        value.as_f? || value.as_i64?.try(&.to_f) || invalid
      {% elsif T == Bool %}
        value.as_bool?.nil? ? invalid : value.as_bool
      {% elsif T == Time %}
        begin
          Time.parse_rfc3339(value.as_s? || invalid)
        rescue Time::Format::Error
          invalid
        end
      {% else %}
        {% raise "Cursor values are String, Int32, Int64, Float64, Bool or Time, not #{T}" %}
      {% end %}
    end

    # The cursor for the page after `rows`: the block returns the last row's
    # sort values as a named tuple. `nil` when `rows` is shorter than a page.
    def next(rows : Array(R), & : R -> NamedTuple) : String? forall R
      return nil if rows.empty? || rows.size < per_page
      values = yield rows.last
      json = JSON.build do |builder|
        builder.object do
          values.each do |key, value|
            builder.field(key.to_s) { write(builder, value) }
          end
        end
      end
      Base64.urlsafe_encode(json, padding: false)
    end

    private def write(builder : JSON::Builder, value : Time) : Nil
      builder.string(value.to_rfc3339(fraction_digits: 9))
    end

    private def write(builder : JSON::Builder, value : String | Int32 | Int64 | Float64 | Bool) : Nil
      value.to_json(builder)
    end

    private def decode(cursor : String) : Hash(String, JSON::Any)
      JSON.parse(Base64.decode_string(cursor)).as_h? || invalid
    rescue Base64::Error | JSON::ParseException
      invalid
    end

    private def invalid : NoReturn
      raise Validation::RequestError.new("cursor", :invalid_cursor, 422)
    end
  end
end
