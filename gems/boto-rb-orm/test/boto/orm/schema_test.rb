# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# What pool.schema reports on both databases, for the types boto-rb-data's TypeCatalog knows.
module SchemaContract
  ITEMS = :schema_items
  BLOBS = :schema_blobs
  ORDERS = :schema_orders
  ODD_TABLE = :'odd"table'
  # The child goes first: a parent with rows still referenced cannot be dropped.
  DROP_STATEMENTS = [
    "DROP TABLE IF EXISTS schema_orders", "DROP TABLE IF EXISTS schema_items", "DROP TABLE IF EXISTS schema_blobs",
    "DROP TABLE IF EXISTS \"odd\"\"table\""
  ].freeze

  def setup_schema_tables
    DROP_STATEMENTS.each { @pool.execute(_1) }
    @pool.execute(items_ddl)
    @pool.execute("CREATE UNIQUE INDEX schema_items_code ON schema_items (code)")
    @pool.execute("CREATE INDEX schema_items_amount_day ON schema_items (amount, issued_on)")
    @pool.execute("CREATE TABLE schema_blobs (id INTEGER PRIMARY KEY NOT NULL, payload #{json_type}, data #{blob_type})")
    @pool.execute('CREATE TABLE "odd""table" (id INTEGER PRIMARY KEY NOT NULL)')
    @pool.execute("CREATE TABLE schema_orders (id INTEGER PRIMARY KEY NOT NULL, item_id INTEGER REFERENCES schema_items (id) " \
                  "ON DELETE CASCADE, other_id INTEGER REFERENCES schema_items (id))")
  end

  def items_ddl
    "CREATE TABLE schema_items (id INTEGER PRIMARY KEY NOT NULL, code VARCHAR(120) NOT NULL DEFAULT 'x', note TEXT, " \
      "amount NUMERIC(10,2), ratio DOUBLE PRECISION, issued_on DATE, happened_at TIMESTAMP, active BOOLEAN, " \
      "count_big BIGINT)"
  end

  def postgres?
    @pool.dialect.name == :postgres
  end

  def json_type
    postgres? ? "JSONB" : "TEXT"
  end

  def blob_type
    postgres? ? "BYTEA" : "BLOB"
  end

  def item_column(name)
    @pool.schema.columns(ITEMS).find { _1.name == name }
  end

  def test_columns_report_the_database_type_and_the_logical_type
    expected = postgres? ? POSTGRES_DB_TYPES : SQLITE_DB_TYPES

    expected.each do |name, db_type|
      assert_equal db_type, item_column(name).db_type, name.to_s
    end
    assert_equal LOGICAL_TYPES, @pool.schema.columns(ITEMS).to_h { [_1.name, _1.type] }
  end

  def test_not_null_default_and_primary_key
    code = item_column(:code)
    note = item_column(:note)

    refute code.null
    assert_match(/x/, code.default)
    assert_nil note.default
    assert note.null
    assert item_column(:id).primary_key
    refute item_column(:code).primary_key
  end

  def test_json_and_blob_types
    columns = @pool.schema.columns(BLOBS).to_h { [_1.name, _1] }

    assert_equal postgres? ? :json : :string, columns[:payload].type
    assert_equal :blob, columns[:data].type
  end

  def test_unique_and_composite_indexes
    indexes = @pool.schema.indexes(ITEMS).to_h { [_1.name, _1] }

    assert_equal [:code], indexes[:schema_items_code].columns
    assert indexes[:schema_items_code].unique
    assert_equal [:amount, :issued_on], indexes[:schema_items_amount_day].columns
    refute indexes[:schema_items_amount_day].unique
  end

  def test_foreign_keys_report_the_column_target_and_action
    keys = @pool.schema.foreign_keys(ORDERS).sort_by { _1.column.to_s }

    assert_equal [Boto::Orm::ForeignKey.new(column: :item_id, table: ITEMS, target_column: :id, on_delete: :cascade),
                  Boto::Orm::ForeignKey.new(column: :other_id, table: ITEMS, target_column: :id, on_delete: nil)], keys
  end

  def test_foreign_keys_of_a_table_without_any_is_empty
    assert_empty @pool.schema.foreign_keys(ITEMS)
    assert_empty @pool.schema.foreign_keys(:schema_missing)
  end

  def test_columns_by_table_matches_one_lookup_per_table
    per_table = @pool.schema.tables.to_h { [_1, @pool.schema.columns(_1)] }

    assert_equal per_table, @pool.schema.columns_by_table
  end

  def test_tables_leave_out_the_database_internals
    tables = @pool.schema.tables

    assert_includes tables, ITEMS
    assert_empty(tables.select { _1.to_s.start_with?("sqlite_") })
  end

  def test_unknown_table_has_no_columns_or_indexes
    assert_empty @pool.schema.columns(:schema_missing)
    assert_empty @pool.schema.indexes(:schema_missing)
  end

  def test_table_name_with_a_double_quote_works_and_is_not_injected
    assert_empty @pool.schema.columns(:'x"; DROP TABLE schema_items; --')
    assert_equal [:id], @pool.schema.columns(ODD_TABLE).map(&:name)
    assert_includes @pool.schema.tables, ITEMS
  end

  POSTGRES_DB_TYPES = {
    id: "integer", code: "character varying(120)", note: "text", amount: "numeric(10,2)",
    ratio: "double precision", issued_on: "date", happened_at: "timestamp without time zone",
    active: "boolean", count_big: "bigint"
  }.freeze
  SQLITE_DB_TYPES = {
    id: "integer", code: "varchar(120)", note: "text", amount: "numeric(10,2)",
    ratio: "double precision", issued_on: "date", happened_at: "timestamp", active: "boolean", count_big: "bigint"
  }.freeze
  LOGICAL_TYPES = {
    id: :integer, code: :string, note: :string, amount: :decimal, ratio: :float, issued_on: :date,
    happened_at: :datetime, active: :boolean, count_big: :integer
  }.freeze
end

class SqliteSchemaTest < Minitest::Test
  include SchemaContract

  def setup
    @dir = Dir.mktmpdir
    @pool = Boto::Orm.connect("sqlite:#{File.join(@dir, 'schema.sqlite3')}", size: 2)
    setup_schema_tables
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@dir)
  end
end

class PostgresSchemaTest < Minitest::Test
  include SchemaContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    setup_schema_tables
  end

  def teardown
    DROP_STATEMENTS.each { @pool.execute(_1) }
    @pool.disconnect
  end

  # One statement for every table is the point of columns_by_table on PostgreSQL; SQLite reads each table with PRAGMA.
  def test_columns_by_table_takes_one_statement
    statements = []
    handle = @pool.instrument { |sql, _seconds| statements << sql }
    @pool.schema.columns_by_table
    @pool.unsubscribe(handle)

    assert_operator statements.size, :<=, 2
  end
end
