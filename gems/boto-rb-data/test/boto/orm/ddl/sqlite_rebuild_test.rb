# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class SqliteRebuildTest < Minitest::Test
  REBUILD = Boto::Orm::Ddl::SqliteRebuild
  FOREIGN_KEY = Boto::Orm::Ddl::ForeignKeyDef
  TEMP_TABLE = :ddl_orders__boto_rebuild
  NESTED_MESSAGE = "SQLite table rebuild cannot run inside a transaction"

  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'rebuild.sqlite3')}")
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end

  def test_add_foreign_key_keeps_rows_types_nulls_and_defaults
    create_customers
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:code, "text", null: false, default: "it's")
      column(:qty, "integer", default: 3)
      column(:active, "boolean", default: true)
      column(:label, "varchar(20)")
    end
    @pool.execute("INSERT INTO ddl_orders (id, code, label) VALUES (1, 'x', 'n')")

    ddl.add_foreign_key(:ddl_orders, :customer_id, :ddl_customers, type: "integer")

    assert_equal [[1, "x", "n", nil]], @pool.select("SELECT id, code, label, customer_id FROM ddl_orders")
    assert_equal "varchar(20)", column(:ddl_orders, :label).db_type
    refute column(:ddl_orders, :code).null
  end

  def test_defaults_are_copied_back_as_they_are
    create_customers
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:code, "text", null: false, default: "it's")
      column(:qty, "integer", default: 3)
      column(:active, "boolean", default: true)
    end

    ddl.add_foreign_key(:ddl_orders, :customer_id, :ddl_customers, type: "integer")
    @pool.execute("INSERT INTO ddl_orders (id) VALUES (1)")

    assert_equal [["it's", 3, 1]], @pool.select("SELECT code, qty, active FROM ddl_orders")
    assert_equal "'it''s'", column(:ddl_orders, :code).default
  end

  def test_composite_key_and_user_indexes_survive
    create_customers
    ddl.create_table(:ddl_links) do
      column(:left_id, "integer")
      column(:right_id, "integer")
      primary_key(%i[left_id right_id])
      column(:code, "text", unique: true)
      column(:note, "text", index: true)
    end
    ddl.add_index(:ddl_links, %i[note code], name: "ddl_links_pair", unique: false)

    ddl.add_foreign_key(:ddl_links, :customer_id, :ddl_customers, type: "integer")

    assert_equal %i[left_id right_id], primary_key_names(:ddl_links)
    assert_equal %i[note code], index_named(:ddl_links, :ddl_links_pair).columns
    assert_includes index_names(:ddl_links), :ddl_links_note_index
    assert_raises(Boto::Orm::UniqueViolation) do
      @pool.execute("INSERT INTO ddl_links (left_id, right_id, code) VALUES (1, 1, 'a'), (1, 1, 'b')")
    end
  end

  def test_unique_column_still_refuses_a_repeated_value
    create_customers
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:code, "text", unique: true)
    end

    ddl.add_foreign_key(:ddl_orders, :customer_id, :ddl_customers, type: "integer")
    @pool.execute("INSERT INTO ddl_orders (id, code) VALUES (1, 'a')")

    assert_raises(Boto::Orm::UniqueViolation) { @pool.execute("INSERT INTO ddl_orders (id, code) VALUES (2, 'a')") }
  end

  def test_autoincrement_does_not_reuse_a_deleted_last_id
    create_customers
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:note, "text")
    end
    3.times { @pool.execute("INSERT INTO ddl_orders (note) VALUES ('a')") }
    @pool.execute("DELETE FROM ddl_orders WHERE id = 3")

    ddl.add_foreign_key(:ddl_orders, :customer_id, :ddl_customers, type: "integer")
    @pool.execute("INSERT INTO ddl_orders (note) VALUES ('d')")

    assert_equal [[1], [2], [4]], @pool.select("SELECT id FROM ddl_orders ORDER BY id")
  end

  def test_foreign_keys_in_both_directions_survive
    create_customers
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      foreign_key(:customer_id, :ddl_customers, type: "integer", on_delete: :cascade)
    end
    ddl.create_table(:ddl_links) do
      primary_key(:id)
      foreign_key(:order_id, :ddl_orders, type: "integer", on_delete: :restrict)
    end

    ddl.add_foreign_key(:ddl_orders, :other_id, :ddl_customers, type: "integer")

    assert_equal [:cascade, nil], @pool.schema.foreign_keys(:ddl_orders).sort_by { it.column.to_s }.map(&:on_delete)
    assert_equal [:ddl_orders], @pool.schema.foreign_keys(:ddl_links).map(&:table)
    @pool.execute("INSERT INTO ddl_orders (id) VALUES (1)")
    @pool.execute("INSERT INTO ddl_links (id, order_id) VALUES (1, 1)")
    assert_raises(Boto::Orm::ForeignKeyViolation) { @pool.execute("DELETE FROM ddl_orders WHERE id = 1") }
  end

  def test_a_new_foreign_key_with_valid_rows_is_kept
    create_customers
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:customer_id, "integer")
    end
    @pool.execute("INSERT INTO ddl_customers (id) VALUES (1)")
    @pool.execute("INSERT INTO ddl_orders (id, customer_id) VALUES (1, 1)")

    rebuild_with_foreign_key(:customer_id)

    assert_equal [[1, 1]], @pool.select("SELECT id, customer_id FROM ddl_orders")
    assert_equal [:ddl_customers], @pool.schema.foreign_keys(:ddl_orders).map(&:table)
  end

  def test_rows_that_violate_the_new_foreign_key_refuse_and_keep_the_table
    create_customers
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:customer_id, "integer")
    end
    @pool.execute("INSERT INTO ddl_orders (id, customer_id) VALUES (1, 9)")

    error = assert_raises(Boto::Orm::ForeignKeyViolation) { rebuild_with_foreign_key(:customer_id) }

    assert_equal "ddl_orders: rows violate the new foreign key", error.message
    assert_equal [[1, 9]], @pool.select("SELECT id, customer_id FROM ddl_orders")
    assert_empty @pool.schema.foreign_keys(:ddl_orders)
    refute_includes @pool.schema.tables, TEMP_TABLE
    assert_equal [[1]], @pool.select("PRAGMA foreign_keys")
  end

  def test_add_foreign_key_not_null_on_a_table_with_rows_refuses_and_keeps_the_table
    create_customers
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:note, "text")
    end
    @pool.execute("INSERT INTO ddl_orders (id, note) VALUES (1, 'n')")

    assert_raises(Boto::Orm::NotNullViolation) do
      ddl.add_foreign_key(:ddl_orders, :customer_id, :ddl_customers, type: "integer", null: false)
    end

    assert_equal [[1, "n"]], @pool.select("SELECT id, note FROM ddl_orders")
    assert_equal %i[id note], column_names(:ddl_orders)
    refute_includes @pool.schema.tables, TEMP_TABLE
    assert_equal [[1]], @pool.select("PRAGMA foreign_keys")
  end

  def test_drop_column_of_a_unique_column
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:code, "text", unique: true)
      column(:note, "text")
    end
    @pool.execute("INSERT INTO ddl_orders (id, code, note) VALUES (1, 'a', 'n')")

    ddl.drop_column(:ddl_orders, :code)

    assert_equal %i[id note], column_names(:ddl_orders)
    assert_equal [[1, "n"]], @pool.select("SELECT id, note FROM ddl_orders")
  end

  def test_drop_column_of_a_foreign_key_removes_the_key
    create_customers
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      foreign_key(:customer_id, :ddl_customers, type: "integer", on_delete: :cascade)
      column(:note, "text")
    end

    ddl.drop_column(:ddl_orders, :customer_id)

    assert_equal %i[id note], column_names(:ddl_orders)
    assert_empty @pool.schema.foreign_keys(:ddl_orders)
  end

  def test_drop_column_with_a_composite_index_drops_the_index
    ddl.create_table(:ddl_orders) do
      primary_key(:id)
      column(:code, "text", unique: true)
      column(:note, "text")
    end
    ddl.add_index(:ddl_orders, %i[code note], name: "ddl_orders_code_note")

    ddl.drop_column(:ddl_orders, :code)

    assert_equal %i[id note], column_names(:ddl_orders)
    refute_includes index_names(:ddl_orders), :ddl_orders_code_note
  end

  def test_it_refuses_to_run_inside_a_transaction
    create_customers
    ddl.create_table(:ddl_orders) { primary_key(:id) }

    error = assert_raises(Boto::Orm::Error) do
      @pool.transaction { ddl.add_foreign_key(:ddl_orders, :customer_id, :ddl_customers, type: "integer") }
    end

    assert_equal NESTED_MESSAGE, error.message
  end

  def test_a_unique_over_several_columns_is_refused_not_dropped
    @pool.execute("CREATE TABLE ddl_pairs (id INTEGER PRIMARY KEY, a TEXT, b TEXT, UNIQUE (a, b))")

    error = assert_raises(Boto::Orm::Error) do
      ddl.add_foreign_key(:ddl_pairs, :customer_id, :ddl_customers, type: "integer")
    end

    assert_equal "ddl_pairs: UNIQUE over several columns cannot be rebuilt yet", error.message
  end

  def test_a_table_with_check_is_refused_and_kept
    create_customers
    @pool.execute("CREATE TABLE ddl_orders (id integer PRIMARY KEY, qty integer CHECK (qty > 0))")

    error = assert_raises(Boto::Orm::Error) { rebuild_with_foreign_key(:customer_id) }

    assert_match(/CHECK/, error.message)
    assert_equal [], @pool.schema.foreign_keys(:ddl_orders)
  end

  def test_a_table_with_a_trigger_is_refused
    create_customers
    @pool.execute("CREATE TABLE ddl_orders (id integer PRIMARY KEY, qty integer)")
    @pool.execute("CREATE TRIGGER ddl_orders_touch AFTER INSERT ON ddl_orders BEGIN SELECT 1; END")

    error = assert_raises(Boto::Orm::Error) { rebuild_with_foreign_key(:customer_id) }

    assert_match(/triggers/, error.message)
  end

  def test_a_table_with_a_composite_foreign_key_is_refused
    @pool.execute("CREATE TABLE ddl_pairs (a integer, b integer, PRIMARY KEY (a, b))")
    @pool.execute("CREATE TABLE ddl_orders (id integer PRIMARY KEY, a integer, b integer, " \
                  "FOREIGN KEY (a, b) REFERENCES ddl_pairs (a, b))")

    error = assert_raises(Boto::Orm::Error) { ddl.drop_column(:ddl_orders, :a) }

    assert_match(/composite foreign key|other than id/, error.message)
  end

  private

  def ddl
    @pool.ddl
  end

  def create_customers
    ddl.create_table(:ddl_customers) { primary_key(:id) }
  end

  def rebuild_with_foreign_key(column)
    key = FOREIGN_KEY.new(column: column, target: :ddl_customers, on_delete: nil)
    REBUILD.new(@pool, :ddl_orders).call { it.with(foreign_keys: [*it.foreign_keys, key]) }
  end

  def column(table, name)
    @pool.schema.columns(table).find { it.name == name }
  end

  def column_names(table)
    @pool.schema.columns(table).map(&:name)
  end

  def primary_key_names(table)
    @pool.schema.columns(table).select(&:primary_key).map(&:name)
  end

  def index_names(table)
    @pool.schema.indexes(table).map(&:name)
  end

  def index_named(table, name)
    @pool.schema.indexes(table).find { it.name == name }
  end
end
