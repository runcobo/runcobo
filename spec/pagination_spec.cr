require "./spec_helper"

describe Runcobo::Pagination do
  it "uses consistent defaults for queries and in-memory lists" do
    pagination = Runcobo::Pagination.new
    pagination.page.should eq(1)
    pagination.per_page.should eq(20)
    pagination.offset.should eq(0)
    pagination.slice((1..30).to_a).should eq((1..20).to_a)
  end

  it "uses the query offset when slicing a list and retains a partial last page" do
    pagination = Runcobo::Pagination.new(2_i64, 2_i64)
    pagination.offset.should eq(2)
    pagination.slice([10, 20, 30, 40, 50]).should eq([30, 40])
    Runcobo::Pagination.new(3, 2).slice([10, 20, 30, 40, 50]).should eq([50])
    Runcobo::Pagination.new(4, 2).slice([10, 20, 30, 40, 50]).should be_empty
    Runcobo::Pagination.new.slice([] of Int32).should be_empty
  end

  it "normalizes missing and nonpositive values and limits oversized inputs" do
    Runcobo::Pagination.new(nil, nil).page.should eq(1)
    Runcobo::Pagination.new(nil, nil).per_page.should eq(20)
    [0_i64, -1_i64, Int64::MIN].each do |value|
      pagination = Runcobo::Pagination.new(value, value)
      pagination.page.should eq(1)
      pagination.per_page.should eq(20)
      pagination.offset.should eq(0)
    end
    Runcobo::Pagination.new(1, 101).per_page.should eq(100)
  end

  it "keeps large offsets in 64 bits and returns an empty list without narrowing them" do
    pagination = Runcobo::Pagination.new(Int64::MAX, Int64::MAX)
    pagination.page.should eq(Int32::MAX)
    pagination.per_page.should eq(100)
    pagination.offset.should eq((Int32::MAX.to_i64 - 1)*100)
    pagination.slice([1, 2]).should be_empty
    largest = Runcobo::Pagination.new(Int64::MAX, Int64::MAX, max_per_page: Int32::MAX)
    largest.offset.should eq((Int32::MAX.to_i64 - 1)*Int32::MAX)
    largest.slice([1, 2]).should be_empty
  end

  it "allows applications to configure the default and maximum page sizes" do
    [nil, 0, -1].each do |size|
      Runcobo::Pagination.new(nil, size, default_per_page: 5, max_per_page: 10).per_page.should eq(5)
    end
    pagination = Runcobo::Pagination.new(2, 99, default_per_page: 5, max_per_page: 10)
    pagination.per_page.should eq(10)
    pagination.offset.should eq(10)
    pagination.slice((1..25).to_a).should eq((11..20).to_a)
  end

  it "rejects invalid page size configuration" do
    [{0, 100}, {-1, 100}, {20, 0}, {20, -1}, {101, 100}].each do |defaults|
      expect_raises(ArgumentError, "default_per_page must be positive and no greater than max_per_page") do
        Runcobo::Pagination.new(default_per_page: defaults[0], max_per_page: defaults[1])
      end
    end
  end
end

private record CursorSpecRow, created_at : Time, id : Int64

describe Runcobo::CursorPagination do
  rows = (1..3).map { |id| CursorSpecRow.new(Time.utc(2026, 12, 20, 8, 0, id, nanosecond: 123_456_000), id.to_i64) }

  it "starts on the first page and shares the page size rules" do
    cursor = Runcobo::CursorPagination.new(nil, 500)
    cursor.after?.should be_false
    cursor.get?(:id, Int64).should be_nil
    cursor.per_page.should eq(100)
    Runcobo::CursorPagination.new("", 0).per_page.should eq(20)
  end

  it "round-trips the last row's sort values through the next cursor" do
    first = Runcobo::CursorPagination.new(nil, 3)
    token = first.next(rows) { |row| {created_at: row.created_at, id: row.id} }.not_nil!
    token.should match(/\A[A-Za-z0-9_-]+\z/)

    second = Runcobo::CursorPagination.new(token, 3)
    second.after?.should be_true
    second.get?(:created_at, Time).should eq(rows.last.created_at)
    second.get?(:id, Int64).should eq(3_i64)
    second.get?("id", Int32).should eq(3)
  end

  it "has no next cursor after a page that isn't full" do
    Runcobo::CursorPagination.new(nil, 4).next(rows) { |row| {id: row.id} }.should be_nil
    Runcobo::CursorPagination.new(nil, 4).next([] of CursorSpecRow) { |row| {id: row.id} }.should be_nil
  end

  it "keeps strings, booleans and floats" do
    token = Runcobo::CursorPagination.new(nil, 1).next([1]) { {name: "Zoë", pinned: true, score: 1.5} }.not_nil!
    cursor = Runcobo::CursorPagination.new(token)
    cursor.get?(:name, String).should eq("Zoë")
    cursor.get?(:pinned, Bool).should be_true
    cursor.get?(:score, Float64).should eq(1.5)
  end

  it "answers a cursor it can't read with a 422" do
    ["%%%", "bm90IGpzb24", Base64.urlsafe_encode("[1]")].each do |bad|
      error = expect_raises(Runcobo::Validation::RequestError) { Runcobo::CursorPagination.new(bad) }
      error.status_code.should eq(422)
    end
    token = Runcobo::CursorPagination.new(nil, 1).next([1]) { {id: "x"} }.not_nil!
    cursor = Runcobo::CursorPagination.new(token)
    expect_raises(Runcobo::Validation::RequestError) { cursor.get?(:id, Int64) }
    expect_raises(Runcobo::Validation::RequestError) { cursor.get?(:created_at, Time) }
  end
end
