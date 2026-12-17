# frozen_string_literal: true

require "test_helper"
require "bigdecimal"

module BulkUpdatingTestShop
  Product = Data.define(:id, :name, :price, :created_at, :updated_at)

  class ProductRepository < Boto::Repository
    entity Product
    table :bulk_update_products
  end

  class Gadget < Boto::Model
    field :name, String, max: 20
    field :qty, Integer
  end

  class GadgetRepository < Boto::Repository
    entity Gadget
    table :bulk_update_gadgets
  end

  PgProduct = Data.define(:id, :name, :price, :created_at, :updated_at)

  class PgProductRepository < Boto::Repository
    entity PgProduct
    table :bulk_update_pg_products
  end

  # One column of each type the casts must keep: integer, bigint, numeric, timestamp, json and a nullable varchar.
  PgTyped = Data.define(:id, :qty, :total, :amount, :happened_at, :payload, :label)

  class PgTypedRepository < Boto::Repository
    entity PgTyped
    table :bulk_update_pg_typed
  end
end

BulkUpdatingTestShop::Gadget.compile!(ids: :integer)

class BulkUpdatingTest < Minitest::Test
  PRODUCTS = BulkUpdatingTestShop::ProductRepository
  GADGETS = BulkUpdatingTestShop::GadgetRepository
  REPOSITORIES = [PRODUCTS, GADGETS].freeze
  NOW = Time.utc(2026, 12, 17, 12)
  LATER = Time.utc(2026, 12, 17, 13)
  TABLES = [
    "CREATE TABLE bulk_update_products (id INTEGER PRIMARY KEY, name VARCHAR(255) UNIQUE, price REAL, " \
    "created_at TIMESTAMP, updated_at TIMESTAMP)",
    "CREATE TABLE bulk_update_gadgets (id INTEGER PRIMARY KEY, name VARCHAR(20) NOT NULL, qty INTEGER NOT NULL, " \
    "created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL)"
  ].freeze

  def setup
    @pool = MemoryPool.open(*TABLES)
    Boto::Database::Connections.register(BulkUpdatingTestShop, @pool)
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
    Boto::Database::Connections.unregister(BulkUpdatingTestShop)
    @pool.disconnect
  end

  def test_update_many_changes_each_row_and_counts_them
    ids = seed_products

    assert_equal 2, PRODUCTS.update_many([{ id: ids[0], price: 10 }, { id: ids[1], name: "bb", price: 20 }])

    assert_equal [["a", 10], ["bb", 20], ["c", 3]], PRODUCTS.all.map { [it.name, it.price] }
  end

  def test_rows_of_different_shapes_are_each_updated
    ids = seed_products

    rows = [{ id: ids[0], price: 10 }, { name: "bb", id: ids[1], price: 20 }, { id: ids[2], name: "cc" }]
    assert_equal 3, PRODUCTS.update_many(rows)

    assert_equal [["a", 10], ["bb", 20], ["cc", 3]], PRODUCTS.all.map { [it.name, it.price] }
  end

  def test_the_same_fields_in_another_order_are_updated_together
    ids = seed_products

    assert_equal 2, PRODUCTS.update_many([{ id: ids[0], price: 4, name: "x" }, { name: "y", price: 5, id: ids[1] }])

    assert_equal %w[x y c], PRODUCTS.all.map(&:name)
  end

  def test_an_id_that_does_not_exist_is_not_counted
    ids = seed_products

    assert_equal 1, PRODUCTS.update_many([{ id: ids[0], price: 5 }, { id: 99, price: 6 }])
    assert_equal 3, PRODUCTS.count
  end

  def test_a_row_without_an_id_raises_with_its_index_and_writes_nothing
    ids = seed_products

    error = assert_raises(ArgumentError) { PRODUCTS.update_many([{ id: ids[0], price: 5 }, { price: 6 }]) }

    assert_equal "update_many: row 1 has no id", error.message
    assert_equal 1, PRODUCTS.find(ids[0]).price
  end

  def test_a_row_with_only_an_id_raises
    ids = seed_products

    error = assert_raises(ArgumentError) { PRODUCTS.update_many([{ id: ids[0] }]) }

    assert_equal "update_many: row 0 has no fields to update", error.message
  end

  def test_managed_fields_and_unknown_fields_are_refused_as_values
    ids = seed_products

    assert_raises(ArgumentError) { PRODUCTS.update_many([{ id: ids[0], created_at: LATER }]) }
    assert_raises(ArgumentError) { PRODUCTS.update_many([{ id: ids[0], updated_at: LATER }]) }
    assert_raises(ArgumentError) { PRODUCTS.update_many([{ id: ids[0], colour: "red" }]) }
  end

  def test_a_model_row_with_an_invalid_value_writes_nothing_and_runs_no_sql
    ids = seed_gadgets

    sqls = sql_during do
      assert_raises(Boto::Model::Invalid) do
        GADGETS.update_many([{ id: ids[0], qty: 5 }, { id: ids[1], qty: "dois" }])
      end
    end

    assert_empty sqls
    assert_equal [1, 2], GADGETS.all.map(&:qty)
  end

  def test_a_model_update_checks_only_the_fields_given_and_reads_no_record
    ids = seed_gadgets

    sqls = sql_during do
      assert_equal 2, GADGETS.update_many([{ id: ids[0], qty: 7 }, { id: ids[1], name: "rolamento" }])
    end

    assert_empty sqls.grep(/\ASELECT/)
    assert_equal [7, 2], GADGETS.all.map(&:qty)
    assert_equal %w[chave rolamento], GADGETS.all.map(&:name)
  end

  def test_sqlite_runs_one_update_per_row_inside_one_transaction
    ids = seed_products

    sqls = sql_during { assert_equal 3, PRODUCTS.update_many(ids.map { { id: it, price: 9 } }) }

    assert_equal 3, sqls.count { it.start_with?("UPDATE") }
    assert_equal 1, sqls.count { it.start_with?("BEGIN") }
    assert_equal 1, sqls.count { it.start_with?("COMMIT") }
    assert_empty sqls.grep(/\ASELECT/)
  end

  def test_a_single_row_is_one_statement_with_no_transaction
    ids = seed_products

    sqls = sql_during { PRODUCTS.update_many([{ id: ids[0], price: 9 }]) }

    assert_equal 1, sqls.size
    assert sqls.first.start_with?("UPDATE")
  end

  def test_a_violation_undoes_every_row
    ids = seed_products

    error = assert_raises(Boto::Repository::UniqueViolation) do
      PRODUCTS.update_many([{ id: ids[2], price: 99 }, { id: ids[1], name: "a" }])
    end

    assert_match(/unique constraint violated/, error.message)
    assert_equal [1, 2, 3], PRODUCTS.all.map { it.price.to_i }
  end

  def test_updated_at_comes_from_one_clock_read_for_every_row
    ids = seed_products
    reads = 0
    PRODUCTS.clock = lambda do
      reads += 1
      LATER
    end

    PRODUCTS.update_many(ids.map { { id: it, price: 4 } })

    assert_equal 1, reads
    assert_equal [LATER], PRODUCTS.all.map(&:updated_at).uniq
  end

  def test_the_bind_limit_does_not_split_sqlite_rows
    ids = seed_products
    PRODUCTS.max_binds = 2

    assert_equal 3, PRODUCTS.update_many(ids.map { { id: it, price: 4 } })
  end

  def test_an_empty_list_runs_no_sql
    sqls = sql_during { assert_equal 0, PRODUCTS.update_many([]) }

    assert_empty sqls
  end

  private

  def seed_products
    PRODUCTS.insert_many([{ name: "a", price: 1 }, { name: "b", price: 2 }, { name: "c", price: 3 }])
    PRODUCTS.all.map(&:id)
  end

  def seed_gadgets
    GADGETS.insert_many([{ name: "chave", qty: 1 }, { name: "pino", qty: 2 }])
    GADGETS.all.map(&:id)
  end

  # The SQL the pool runs inside the block, in order.
  def sql_during
    sqls = []
    handle = @pool.instrument { |sql, _seconds| sqls << sql }
    yield
    sqls
  ensure
    @pool.unsubscribe(handle)
  end
end

class PostgresBulkUpdatingTest < Minitest::Test
  PRODUCTS = BulkUpdatingTestShop::PgProductRepository
  TYPED = BulkUpdatingTestShop::PgTypedRepository
  NOW = Time.utc(2026, 12, 17, 12)
  LATER = Time.utc(2026, 12, 17, 13)
  # A row of one price and updated_at binds three values: six binds make batches of two rows.
  TWO_ROW_BINDS = 6

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    @pool.execute("DROP TABLE IF EXISTS bulk_update_pg_products")
    @pool.execute("DROP TABLE IF EXISTS bulk_update_pg_typed")
    @pool.execute("CREATE TABLE bulk_update_pg_products (id SERIAL PRIMARY KEY, name VARCHAR(255) UNIQUE, " \
                  "price INTEGER NOT NULL, created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL)")
    @pool.execute("CREATE TABLE bulk_update_pg_typed (id BIGINT PRIMARY KEY, qty INTEGER, total BIGINT, " \
                  "amount NUMERIC(10, 2), happened_at TIMESTAMP, payload JSON, label VARCHAR(255))")
    Boto::Database::Connections.register(BulkUpdatingTestShop, @pool)
    [PRODUCTS, TYPED].each { it.prepare!(@pool) }
    PRODUCTS.clock = -> { NOW }
  end

  def teardown
    PRODUCTS.clock = nil
    PRODUCTS.max_binds = nil
    Boto::Database::Connections.unregister(BulkUpdatingTestShop)
    @pool.execute("DROP TABLE IF EXISTS bulk_update_pg_products")
    @pool.execute("DROP TABLE IF EXISTS bulk_update_pg_typed")
    @pool.disconnect
  end

  def test_one_statement_per_shape_and_batch_inside_a_transaction
    ids = seed_products
    PRODUCTS.max_binds = TWO_ROW_BINDS
    rows = ids.first(3).map { { id: it, price: 5 } } + [{ id: ids.last, name: "d2", price: 6 }]

    sqls = sql_during { assert_equal 4, PRODUCTS.update_many(rows) }

    assert_equal 3, sqls.count { it.start_with?("UPDATE") }
    assert_equal 1, sqls.count { it.start_with?("BEGIN") }
    assert_equal 1, sqls.count { it.start_with?("COMMIT") }
    assert_empty sqls.grep(/\ASELECT/)
    assert_equal [5, 5, 5, 6], PRODUCTS.all.map(&:price)
  end

  def test_a_shape_that_fits_one_batch_is_one_update_with_no_transaction
    ids = seed_products
    rows = ids.map { { id: it, price: 7 } }

    sqls = sql_during { assert_equal 4, PRODUCTS.update_many(rows) }

    assert_equal 1, sqls.size
    expected = 'UPDATE "bulk_update_pg_products" SET "price" = "v"."price", "updated_at" = "v"."updated_at" ' \
               "FROM (VALUES ($1::integer, $2::integer, $3::timestamp without time zone), " \
               "($4::integer, $5::integer, $6::timestamp without time zone), " \
               "($7::integer, $8::integer, $9::timestamp without time zone), " \
               "($10::integer, $11::integer, $12::timestamp without time zone)) " \
               'AS "v" ("id", "price", "updated_at") ' \
               'WHERE "bulk_update_pg_products"."id" = "v"."id"'
    assert_equal expected, sqls.first
  end

  def test_the_casts_keep_the_column_types_for_each_value
    seed_typed
    rows = [
      { id: 1, qty: 5, total: 2**40, amount: BigDecimal("12.50"), happened_at: LATER, payload: { "a" => 1 },
        label: "x" },
      { id: 2, qty: nil, total: nil, amount: nil, happened_at: nil, payload: nil, label: nil }
    ]

    sqls = sql_during { assert_equal 2, TYPED.update_many(rows) }

    assert_includes sqls.first, "$2::numeric(10,2)"
    assert_includes sqls.first, "$3::timestamp without time zone"
    assert_includes sqls.first, "$5::json"
    first = TYPED.find(1)
    assert_equal [5, 2**40, BigDecimal("12.50"), LATER, "x"],
                 [first.qty, first.total, first.amount, first.happened_at, first.label]
    second = TYPED.find(2)
    assert_equal [nil, nil, nil, nil], [second.qty, second.total, second.amount, second.happened_at]
  end

  def test_a_violation_in_a_later_batch_rolls_back_the_whole_write
    ids = seed_products
    PRODUCTS.max_binds = TWO_ROW_BINDS
    rows = ids.first(3).map { { id: it, price: 9 } } + [{ id: ids.last, name: "a" }]

    assert_raises(Boto::Repository::UniqueViolation) { PRODUCTS.update_many(rows) }

    assert_equal [1, 2, 3, 4], PRODUCTS.all.map(&:price)
  end

  def test_ids_that_do_not_exist_are_not_counted
    ids = seed_products

    rows = [{ id: ids[0], price: 5 }, { id: 999, price: 6 }, { id: 1000, name: "zz" }]
    assert_equal 1, PRODUCTS.update_many(rows)
  end

  def test_many_batches_update_every_row
    ids = seed_products
    PRODUCTS.max_binds = TWO_ROW_BINDS

    assert_equal 4, PRODUCTS.update_many(ids.map { { id: it, price: 7 } })
    assert_equal [7, 7, 7, 7], PRODUCTS.all.map(&:price)
  end

  def test_the_same_fields_in_another_order_are_one_statement
    ids = seed_products

    sqls = sql_during do
      PRODUCTS.update_many([{ id: ids[0], price: 4, name: "x" }, { name: "y", price: 5, id: ids[1] }])
    end

    assert_equal 1, sqls.count { it.start_with?("UPDATE") }
    refute(sqls.any? { it.start_with?("BEGIN") })
  end

  private

  def seed_products
    PRODUCTS.insert_many(
      [{ name: "a", price: 1 }, { name: "b", price: 2 }, { name: "c", price: 3 }, { name: "d", price: 4 }]
    )
    PRODUCTS.all.map(&:id)
  end

  def seed_typed
    @pool.execute("INSERT INTO bulk_update_pg_typed (id, qty, total, amount, happened_at, payload, label) VALUES " \
                  "(1, 1, 1, 1, '2026-12-17 12:00:00', NULL, 'old'), (2, 2, 2, 2, '2026-12-17 12:00:00', NULL, 'old')")
  end

  # The SQL the pool runs inside the block, in order.
  def sql_during
    sqls = []
    handle = @pool.instrument { |sql, _seconds| sqls << sql }
    yield
    sqls
  ensure
    @pool.unsubscribe(handle)
  end
end
