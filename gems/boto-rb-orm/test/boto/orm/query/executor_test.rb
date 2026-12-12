# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# The finals of pool.query on both databases: Hashes with Symbol keys, values as the driver returns them.
module ExecutorContract
  ITEMS = :executor_items
  QUOTED = :executor_quoted
  ODD_COLUMN = :'odd"name'

  def setup_executor_tables
    @pool.execute("DROP TABLE IF EXISTS executor_items")
    @pool.execute("DROP TABLE IF EXISTS executor_quoted")
    @pool.execute("CREATE TABLE executor_items (id INTEGER PRIMARY KEY, kind TEXT, quantity INTEGER)")
    @pool.execute("INSERT INTO executor_items (id, kind, quantity) VALUES (1, 'a', 10), (2, 'b', 20), (3, 'b', 30)")
    @pool.execute('CREATE TABLE executor_quoted (id INTEGER PRIMARY KEY, "odd""name" TEXT)')
    @pool.execute("INSERT INTO executor_quoted (id, \"odd\"\"name\") VALUES (1, 'x')")
  end

  def items
    @pool.query(ITEMS)
  end

  def test_all_returns_hashes_with_symbol_keys_in_order
    rows = items.where(kind: "b").order(:id).all

    assert_equal [{ id: 2, kind: "b", quantity: 20 }, { id: 3, kind: "b", quantity: 30 }], rows
  end

  def test_all_with_a_select_returns_only_those_columns
    assert_equal [{ quantity: 10 }], items.select(:quantity).where(id: 1).all
  end

  def test_first_returns_a_hash_or_nil
    assert_equal({ id: 1, kind: "a", quantity: 10 }, items.order(:id).first)
    assert_nil items.where(kind: "zzz").first
  end

  def test_count_returns_an_integer
    assert_equal 2, items.where(kind: "b").count
    assert_equal 3, items.count
  end

  def test_exists_answers_with_a_boolean
    assert_equal true, items.where(kind: "a").exists?
    assert_equal false, items.where(kind: "zzz").exists?
  end

  def test_delete_returns_the_removed_rows
    assert_equal 2, items.where(kind: "b").delete
    assert_equal [1], items.order(:id).all.map { _1[:id] }
  end

  def test_delete_without_a_where_raises_and_removes_nothing
    assert_raises(ArgumentError) { items.delete }
    assert_equal 3, items.count
  end

  def test_column_with_a_double_quote_in_its_name
    query = @pool.query(QUOTED).select(:id, ODD_COLUMN).where(**{ ODD_COLUMN => "x" })

    assert_equal [{ id: 1, ODD_COLUMN => "x" }], query.all
  end
end

class SqliteExecutorTest < Minitest::Test
  include ExecutorContract

  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'executor.sqlite3')}", size: 2)
    setup_executor_tables
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end
end

class PostgresExecutorTest < Minitest::Test
  include ExecutorContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    setup_executor_tables
  end

  def teardown
    @pool.execute("DROP TABLE IF EXISTS executor_items")
    @pool.execute("DROP TABLE IF EXISTS executor_quoted")
    @pool.disconnect
  end
end
