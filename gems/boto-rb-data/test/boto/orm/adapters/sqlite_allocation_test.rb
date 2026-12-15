# frozen_string_literal: true

require "test_helper"

class SqliteAllocationTest < Minitest::Test
  ROWS = 20
  SELECTS = 200
  WARMUP_SELECTS = 3
  # Measured 102 with YJIT on and off. Per row: the driver's frozen Array and its 2 Strings (3, 62 in total),
  # the decoded copy of the row and the Time (2, 40 in total). Rounded up to the next ten.
  MAX_ALLOCATIONS_PER_SELECT = 110
  SQL = "SELECT id, name, happened_at FROM measured ORDER BY id"

  def setup
    @adapter = Boto::Orm::Adapters::Sqlite.connect(database: ":memory:")
    @adapter.execute("CREATE TABLE measured (id INTEGER PRIMARY KEY, name TEXT, happened_at TEXT)")
    ROWS.times do |index|
      @adapter.insert("INSERT INTO measured (name, happened_at) VALUES (?, ?)",
                      ["row #{index}", "2024-01-02 03:04:05.123456"])
    end
  end

  def teardown
    @adapter.close
  end

  def test_select_of_twenty_rows_with_decoders_stays_under_the_ceiling
    decoders = [nil, nil, Boto::Orm::Decoder.for(:time, :sqlite)]
    WARMUP_SELECTS.times { @adapter.select(SQL, decoders: decoders) }

    total = allocations_during { SELECTS.times { @adapter.select(SQL, decoders: decoders) } }
    per_select = total / SELECTS

    assert_operator per_select, :<=, MAX_ALLOCATIONS_PER_SELECT, "allocated #{per_select} objects per select"
  end
end
