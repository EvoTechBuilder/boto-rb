# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "support/adapter_contract"

class SqliteAdapterTest < Minitest::Test
  include AdapterContract

  def open_adapter
    Boto::Orm::Adapters::Sqlite.connect(database: ":memory:")
  end

  def schema_statements
    [
      "CREATE TABLE contract_parents (id INTEGER PRIMARY KEY)",
      "CREATE TABLE contract_items (id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT NOT NULL, code TEXT UNIQUE, " \
      "quantity INTEGER, active BOOLEAN, amount NUMERIC(10,2), issued_on DATE, happened_at TEXT, payload TEXT, " \
      "parent_id INTEGER REFERENCES contract_parents(id))"
    ]
  end

  def test_connect_turns_foreign_keys_on
    assert_equal [[1]], @adapter.select("PRAGMA foreign_keys")
  end

  def test_file_database_uses_wal
    Dir.mktmpdir do |dir|
      adapter = Boto::Orm::Adapters::Sqlite.connect(database: File.join(dir, "boto.sqlite3"))

      assert_equal [["wal"]], adapter.select("PRAGMA journal_mode")
    ensure
      adapter&.close
    end
  end

  def test_connection_failure_does_not_carry_the_driver_error
    error = assert_raises(Boto::Orm::ConnectionError) do
      Boto::Orm::Adapters::Sqlite.connect(database: "/nonexistent-boto-dir/boto.sqlite3")
    end

    assert_equal "could not connect (SQLite3::CantOpenException)", error.message
    assert_nil error.cause
  end

  def test_statement_is_usable_after_a_failed_insert
    insert_item(label: "a", code: "same")
    assert_raises(Boto::Orm::UniqueViolation) { insert_item(label: "b", code: "same") }

    assert_equal [["a"]], @adapter.select("SELECT label FROM contract_items WHERE code = ?", ["same"])
  end

  def test_nested_select_of_the_same_sql_gets_its_own_statement
    insert_item(label: "a")
    sql = "SELECT label FROM contract_items WHERE label = ?"
    outer = []
    inner = nil

    @adapter.select(sql, ["a"]) do |row|
      outer << row
      inner = @adapter.select(sql, ["a"])
    end

    assert_equal [["a"]], outer
    assert_equal [["a"]], inner
  end

  def test_binds_go_through_the_encoder
    time = Time.utc(2024, 1, 2, 3, 4, 5, 123_456)

    assert_equal [["2024-01-02 03:04:05.123456"]], @adapter.select("SELECT ?", [time])
  end
end
