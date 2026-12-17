# frozen_string_literal: true

require "test_helper"

module UpsertTestShop
  Product = Data.define(:id, :sku, :name, :price, :created_at, :updated_at)
  Stock = Data.define(:id, :store_id, :sku, :qty)

  class ProductRepository < Boto::Repository
    entity Product
    table :upsert_products
  end

  class StockRepository < Boto::Repository
    entity Stock
    table :upsert_stock
  end

  class Label < Boto::Model
    field :label, String, max: 50
    field :uses, Integer
  end

  class LabelRepository < Boto::Repository
    entity Label
    table :upsert_labels
  end

  PgProduct = Data.define(:id, :sku, :name, :price, :created_at, :updated_at)

  class PgProductRepository < Boto::Repository
    entity PgProduct
    table :upsert_pg_products
  end

  PgStock = Data.define(:id, :store_id, :sku, :qty)

  class PgStockRepository < Boto::Repository
    entity PgStock
    table :upsert_pg_stock
  end
end

UpsertTestShop::Label.compile!(ids: :integer)

# Collects the SQL the pool runs while the block runs, as the bulk tests do.
module UpsertCapture
  def sql_during
    sqls = []
    handle = @pool.instrument { |sql, _seconds| sqls << sql }
    yield
    sqls
  ensure
    @pool.unsubscribe(handle)
  end
end

class UpsertTest < Minitest::Test
  include UpsertCapture

  PRODUCTS = UpsertTestShop::ProductRepository
  STOCK = UpsertTestShop::StockRepository
  LABELS = UpsertTestShop::LabelRepository
  REPOSITORIES = [PRODUCTS, STOCK, LABELS].freeze
  NOW = Time.utc(2026, 12, 17, 12)
  LATER = Time.utc(2026, 12, 17, 13)
  # A product row binds five values (sku, name, price, created_at, updated_at): ten binds make batches of two rows.
  TWO_ROW_BINDS = 10
  TABLES = [
    "CREATE TABLE upsert_products (id INTEGER PRIMARY KEY, sku VARCHAR(20) NOT NULL UNIQUE, " \
    "name VARCHAR(255) NOT NULL, price REAL NOT NULL, created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL)",
    "CREATE TABLE upsert_stock (id INTEGER PRIMARY KEY, store_id INTEGER NOT NULL, sku VARCHAR(20) NOT NULL, " \
    "qty INTEGER NOT NULL, UNIQUE (store_id, sku))",
    "CREATE TABLE upsert_labels (id INTEGER PRIMARY KEY, label VARCHAR(50) NOT NULL UNIQUE, uses INTEGER NOT NULL, " \
    "created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL)"
  ].freeze

  def setup
    @pool = MemoryPool.open(*TABLES)
    Boto::Database::Connections.register(UpsertTestShop, @pool)
    REPOSITORIES.each do |repository|
      repository.prepare!(@pool)
      repository.clock = -> { NOW }
    end
  end

  def teardown
    REPOSITORIES.each do |repository|
      repository.clock = nil
      repository.max_binds = nil
    end
    LABELS.id_generator = nil
    Boto::Database::Connections.unregister(UpsertTestShop)
    @pool.disconnect
  end

  def test_upsert_inserts_when_the_key_is_absent_and_updates_when_present
    PRODUCTS.upsert({ sku: "A", name: "Caneca", price: 10 }, unique_by: :sku)
    PRODUCTS.upsert({ sku: "A", name: "Caneca nova", price: 12 }, unique_by: :sku)

    assert_equal [["A", "Caneca nova", 12]], PRODUCTS.all.map { [it.sku, it.name, it.price] }
  end

  def test_a_composite_unique_by_matches_the_index_whatever_the_order
    STOCK.upsert({ store_id: 1, sku: "A", qty: 1 }, unique_by: %i[store_id sku])
    STOCK.upsert({ store_id: 1, sku: "A", qty: 5 }, unique_by: %i[sku store_id])

    assert_equal [5], STOCK.all.map(&:qty)
  end

  def test_update_limits_the_columns_changed_on_conflict
    PRODUCTS.upsert({ sku: "A", name: "Caneca", price: 10 }, unique_by: :sku)
    PRODUCTS.upsert({ sku: "A", name: "Outro", price: 99 }, unique_by: :sku, update: [:price])

    assert_equal ["Caneca", 99], PRODUCTS.all.map { [it.name, it.price] }.first
  end

  def test_an_empty_update_raises
    error = assert_raises(ArgumentError) do
      PRODUCTS.upsert({ sku: "A", name: "a", price: 1 }, unique_by: :sku, update: [])
    end

    assert_match(/needs at least one column/, error.message)
  end

  def test_update_names_a_column_that_is_not_sent_raises
    error = assert_raises(ArgumentError) do
      PRODUCTS.upsert({ sku: "A", name: "a", price: 1 }, unique_by: :sku, update: [:created_at])
    end

    assert_match(/created_at is not sent/, error.message)
  end

  def test_a_row_with_nothing_to_update_raises
    error = assert_raises(ArgumentError) do
      STOCK.upsert({ store_id: 1, sku: "A" }, unique_by: %i[store_id sku])
    end

    assert_match(/no column to update/, error.message)
  end

  def test_unique_by_must_be_in_the_row
    assert_raises(ArgumentError) { PRODUCTS.upsert({ name: "a", price: 1 }, unique_by: :sku) }
  end

  def test_created_at_is_kept_on_conflict_and_updated_at_moves
    PRODUCTS.upsert({ sku: "A", name: "a", price: 1 }, unique_by: :sku)
    PRODUCTS.clock = -> { LATER }
    product = PRODUCTS.upsert({ sku: "A", name: "b", price: 2 }, unique_by: :sku)

    assert_equal [NOW, LATER], [product.created_at, product.updated_at]
  end

  def test_an_index_the_table_lacks_raises_without_writing
    error = nil
    sqls = sql_during do
      error = assert_raises(Boto::Repository::UnknownUniqueIndex) do
        PRODUCTS.upsert({ sku: "A", name: "a", price: 1 }, unique_by: :name)
      end
    end

    assert_includes error.message, "(sku)"
    assert_includes error.message, "(id)"
    assert_empty sqls.grep(/\AINSERT/)
    assert_equal 0, PRODUCTS.count
  end

  def test_the_primary_key_is_a_valid_unique_by
    LABELS.id_generator = -> { 7 }
    LABELS.upsert({ label: "ruby", uses: 1 }, unique_by: :id)
    LABELS.upsert({ label: "rails", uses: 2 }, unique_by: :id)

    assert_equal [["rails", 2]], LABELS.all.map { [it.label, it.uses] }
  end

  def test_upsert_returns_the_entity_written
    product = PRODUCTS.upsert({ sku: "A", name: "Caneca", price: 10 }, unique_by: :sku)

    assert_instance_of UpsertTestShop::Product, product
    assert_equal "Caneca", product.name
  end

  def test_upsert_of_a_model_returns_the_record
    record = LABELS.upsert({ label: "ruby", uses: 1 }, unique_by: :label)
    again = LABELS.upsert({ label: "ruby", uses: 4 }, unique_by: :label)

    assert_instance_of UpsertTestShop::Label, record
    assert_equal [record.id, 4], [again.id, again.uses]
  end

  def test_upsert_on_sqlite_runs_the_insert_and_then_a_read
    warm_up_indexes
    sqls = sql_during { PRODUCTS.upsert({ sku: "A", name: "a", price: 1 }, unique_by: :sku) }

    assert_equal 2, sqls.size
    assert sqls.first.start_with?("INSERT")
    assert sqls.last.start_with?("SELECT")
  end

  def test_the_insert_names_the_conflict_target_and_the_excluded_columns
    warm_up_indexes
    insert = sql_during { PRODUCTS.upsert({ sku: "A", name: "a", price: 1 }, unique_by: :sku) }.first

    assert_includes insert, %(ON CONFLICT (`sku`) DO UPDATE SET )
    assert_includes insert, %(`name` = excluded.`name`)
    refute_includes insert, %(`created_at` = excluded)
  end

  # The first upsert of a repository reads its unique indexes; the tests that count statements run after it.
  def warm_up_indexes
    PRODUCTS.upsert({ sku: "warm", name: "w", price: 0 }, unique_by: :sku)
  end

  def test_the_unique_indexes_are_read_once_on_the_first_upsert
    first = sql_during { PRODUCTS.upsert({ sku: "A", name: "a", price: 1 }, unique_by: :sku) }
    second = sql_during { PRODUCTS.upsert({ sku: "A", name: "b", price: 2 }, unique_by: :sku) }

    assert_equal 1, first.count { it.start_with?("PRAGMA index_list") }
    assert_empty second.grep(/\APRAGMA/)
  end

  def test_upsert_many_writes_in_batches_inside_a_transaction
    PRODUCTS.max_binds = TWO_ROW_BINDS
    rows = (1..5).map { { sku: "S#{it}", name: "n#{it}", price: it } }

    sqls = sql_during { assert_equal 5, PRODUCTS.upsert_many(rows, unique_by: :sku) }

    assert_equal 3, sqls.count { it.start_with?("INSERT") }
    assert_equal 5, PRODUCTS.count
  end

  def test_upsert_many_counts_the_rows_it_updated_too
    rows = [{ sku: "A", name: "a", price: 1 }, { sku: "B", name: "b", price: 2 }]
    PRODUCTS.upsert_many(rows, unique_by: :sku)

    assert_equal 2, PRODUCTS.upsert_many(rows.map { it.merge(price: 9) }, unique_by: :sku)
    assert_equal [9, 9], PRODUCTS.all.map(&:price)
  end

  def test_upsert_many_of_no_rows_is_zero_without_sql
    sqls = sql_during { assert_equal 0, PRODUCTS.upsert_many([], unique_by: :sku) }

    assert_empty sqls
  end

  def test_upsert_many_with_rows_of_other_fields_raises
    error = assert_raises(ArgumentError) do
      PRODUCTS.upsert_many([{ sku: "A", name: "a", price: 1 }, { sku: "B", name: "b" }], unique_by: :sku)
    end

    assert_equal "insert_many: row 1 has other fields than row 0", error.message
  end

  # PostgreSQL refuses one statement touching a row twice and SQLite keeps the last: both refuse it before any SQL.
  def test_upsert_many_with_a_repeated_key_raises_before_any_sql
    rows = [{ sku: "A", name: "a", price: 1 }, { sku: "B", name: "b", price: 2 }, { sku: "A", name: "c", price: 3 }]
    PRODUCTS.upsert_many(rows.first(1), unique_by: :sku)

    error = nil
    sqls = sql_during { error = assert_raises(ArgumentError) { PRODUCTS.upsert_many(rows, unique_by: :sku) } }

    assert_equal "upsert_many: row 2 repeats the unique_by of row 0", error.message
    assert_empty sqls
  end

  def test_the_unique_indexes_of_the_sqlite_table_are_read
    indexes = @pool.schema.indexes(:upsert_stock)

    assert(indexes.any? { it.unique && it.columns == %i[store_id sku] })
  end
end

class PostgresUpsertTest < Minitest::Test
  include UpsertCapture

  PRODUCTS = UpsertTestShop::PgProductRepository
  STOCK = UpsertTestShop::PgStockRepository
  NOW = Time.utc(2026, 12, 17, 12)
  # A product row binds five values: ten binds make batches of two rows.
  TWO_ROW_BINDS = 10

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    drop_tables
    @pool.execute("CREATE TABLE upsert_pg_products (id SERIAL PRIMARY KEY, sku VARCHAR(20) NOT NULL UNIQUE, " \
                  "name VARCHAR(255) NOT NULL, price INTEGER NOT NULL, created_at TIMESTAMP NOT NULL, " \
                  "updated_at TIMESTAMP NOT NULL)")
    @pool.execute("CREATE TABLE upsert_pg_stock (id SERIAL PRIMARY KEY, store_id INTEGER NOT NULL, " \
                  "sku VARCHAR(20) NOT NULL, qty INTEGER NOT NULL, UNIQUE (store_id, sku))")
    Boto::Database::Connections.register(UpsertTestShop, @pool)
    [PRODUCTS, STOCK].each { it.prepare!(@pool) }
    PRODUCTS.clock = -> { NOW }
  end

  def teardown
    PRODUCTS.clock = nil
    PRODUCTS.max_binds = nil
    Boto::Database::Connections.unregister(UpsertTestShop)
    drop_tables
    @pool.disconnect
  end

  def drop_tables
    @pool.execute("DROP TABLE IF EXISTS upsert_pg_products")
    @pool.execute("DROP TABLE IF EXISTS upsert_pg_stock")
  end

  def warm_up_indexes
    PRODUCTS.upsert({ sku: "warm", name: "w", price: 0 }, unique_by: :sku)
  end

  def test_upsert_is_one_statement_that_returns_the_row
    warm_up_indexes
    sqls = sql_during { @result = PRODUCTS.upsert({ sku: "A", name: "a", price: 1 }, unique_by: :sku) }

    assert_equal 1, sqls.size
    assert_includes sqls.first, "RETURNING"
    assert_equal %w[A a], [@result.sku, @result.name]
  end

  def test_upsert_many_sql_names_the_conflict_target_and_the_set_list
    rows = [{ sku: "A", name: "a", price: 1 }]
    expected = 'INSERT INTO "upsert_pg_products" ("sku", "name", "price", "created_at", "updated_at") ' \
               "VALUES ($1, $2, $3, $4, $5) ON CONFLICT (\"sku\") DO UPDATE SET \"name\" = excluded.\"name\", " \
               "\"price\" = excluded.\"price\", \"updated_at\" = excluded.\"updated_at\""

    warm_up_indexes
    sqls = sql_during { PRODUCTS.upsert_many(rows, unique_by: :sku) }

    assert_equal [expected], sqls
  end

  def test_an_unknown_index_raises_without_writing
    sqls = sql_during do
      assert_raises(Boto::Repository::UnknownUniqueIndex) do
        PRODUCTS.upsert({ sku: "A", name: "a", price: 1 }, unique_by: :name)
      end
    end

    assert_empty sqls.grep(/\AINSERT/)
  end

  def test_composite_keys_are_read_from_the_database_and_matched
    STOCK.upsert_many([{ store_id: 1, sku: "A", qty: 1 }], unique_by: %i[store_id sku])
    STOCK.upsert_many([{ store_id: 1, sku: "A", qty: 4 }], unique_by: %i[sku store_id])

    assert_equal [4], STOCK.all.map(&:qty)
    assert(@pool.schema.indexes(:upsert_pg_stock).any? { it.unique && it.columns == %i[store_id sku] })
  end

  def test_upsert_many_writes_in_batches_inside_a_transaction
    PRODUCTS.max_binds = TWO_ROW_BINDS
    rows = (1..5).map { { sku: "S#{it}", name: "n#{it}", price: it } }

    sqls = sql_during { assert_equal 5, PRODUCTS.upsert_many(rows, unique_by: :sku) }

    assert_equal 3, sqls.count { it.start_with?("INSERT") }
    assert_equal 1, sqls.count { it.start_with?("BEGIN") }
    assert_equal 5, PRODUCTS.count
  end
end
