# frozen_string_literal: true

require "test_helper"

module BulkWritingTestShop
  Product = Data.define(:id, :name, :price, :created_at, :updated_at)
  Tag = Data.define(:id, :label)

  class ProductRepository < Boto::Repository
    entity Product
    table :bulk_products
  end

  class TagRepository < Boto::Repository
    entity Tag
    table :bulk_tags
  end

  class Gadget < Boto::Model
    field :name, String, max: 20
    field :qty, Integer
  end

  class GadgetRepository < Boto::Repository
    entity Gadget
    table :bulk_gadgets
  end

  class Note < Boto::Model
    field :body, String
  end

  class NoteRepository < Boto::Repository
    entity Note
    table :bulk_notes
  end

  PgProduct = Data.define(:id, :name, :price, :created_at, :updated_at)

  class PgProductRepository < Boto::Repository
    entity PgProduct
    table :bulk_pg_products
  end
end

BulkWritingTestShop::Gadget.compile!(ids: :integer)
BulkWritingTestShop::Note.compile!(ids: :uuid_v4)

class BulkWritingTest < Minitest::Test
  PRODUCTS = BulkWritingTestShop::ProductRepository
  TAGS = BulkWritingTestShop::TagRepository
  GADGETS = BulkWritingTestShop::GadgetRepository
  NOTES = BulkWritingTestShop::NoteRepository
  REPOSITORIES = [PRODUCTS, TAGS, GADGETS, NOTES].freeze
  NOW = Time.utc(2026, 12, 17, 12)
  LATER = Time.utc(2026, 12, 17, 13)
  UUID_V4 = /\A\h{8}-\h{4}-4\h{3}-[89ab]\h{3}-\h{12}\z/
  # Product rows bind four values (name, price, created_at, updated_at): eight binds make batches of two rows.
  TWO_ROW_BINDS = 8
  class BOOM < StandardError
  end
  TABLES = [
    "CREATE TABLE bulk_products (id INTEGER PRIMARY KEY, name VARCHAR(255) UNIQUE, price REAL, " \
    "created_at TIMESTAMP, updated_at TIMESTAMP)",
    "CREATE TABLE bulk_tags (id INTEGER PRIMARY KEY, label VARCHAR(255))",
    "CREATE TABLE bulk_gadgets (id INTEGER PRIMARY KEY, name VARCHAR(20) NOT NULL, qty INTEGER NOT NULL, " \
    "created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL)",
    "CREATE TABLE bulk_notes (id VARCHAR(36) PRIMARY KEY, body VARCHAR(255) NOT NULL, " \
    "created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL)"
  ].freeze

  def setup
    @pool = MemoryPool.open(*TABLES)
    Boto::Database::Connections.register(BulkWritingTestShop, @pool)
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
    BulkWritingTestShop::NoteRepository.id_generator = nil
    Boto::Database::Connections.unregister(BulkWritingTestShop)
    @pool.disconnect
  end

  def test_insert_many_writes_every_row_and_returns_the_count
    assert_equal 2, PRODUCTS.insert_many([{ name: "Caneca", price: 29 }, { name: "Copo", price: 12 }])

    assert_equal %w[Caneca Copo], PRODUCTS.all.map(&:name)
  end

  def test_insert_many_of_a_model_builds_each_record_and_writes_it
    assert_equal 2, GADGETS.insert_many([{ name: "chave", qty: 1 }, { name: "pino", qty: 2 }])

    assert_equal [1, 2], GADGETS.all.map(&:qty)
  end

  def test_the_clock_is_read_once_so_every_row_has_the_same_timestamps
    reads = 0
    PRODUCTS.clock = lambda do
      reads += 1
      NOW
    end

    PRODUCTS.insert_many([{ name: "a", price: 1 }, { name: "b", price: 2 }, { name: "c", price: 3 }])

    assert_equal 1, reads
    assert_equal [NOW], PRODUCTS.all.flat_map { [it.created_at, it.updated_at] }.uniq
  end

  def test_rows_of_different_shapes_raise_with_the_index_of_the_first_different_row
    error = assert_raises(ArgumentError) do
      PRODUCTS.insert_many([{ name: "a", price: 1 }, { name: "b", price: 2 }, { name: "c" }])
    end

    assert_equal "insert_many: row 2 has other fields than row 0", error.message
    assert_equal 0, PRODUCTS.count
  end

  def test_the_same_fields_in_another_order_are_the_same_shape
    assert_equal 2, PRODUCTS.insert_many([{ name: "a", price: 1 }, { price: 2, name: "b" }])
  end

  def test_an_unknown_field_raises_and_writes_nothing
    assert_raises(ArgumentError) { PRODUCTS.insert_many([{ name: "a", colour: "red" }]) }
    assert_raises(Boto::Model::Invalid) { GADGETS.insert_many([{ name: "a", qty: 1, colour: "red" }]) }

    assert_equal 0, PRODUCTS.count
  end

  def test_managed_fields_are_refused_as_values
    assert_raises(ArgumentError) { PRODUCTS.insert_many([{ id: 5, name: "a", price: 1 }]) }
    assert_raises(ArgumentError) { PRODUCTS.insert_many([{ name: "a", price: 1, created_at: LATER }]) }
    assert_raises(ArgumentError) { GADGETS.insert_many([{ name: "a", qty: 1, updated_at: LATER }]) }
  end

  def test_a_model_row_with_an_invalid_type_writes_nothing_and_runs_no_sql
    sqls = sql_during do
      assert_raises(Boto::Model::Invalid) do
        GADGETS.insert_many([{ name: "chave", qty: 1 }, { name: "pino", qty: "dois" }])
      end
    end

    assert_empty sqls
    assert_equal 0, GADGETS.count
  end

  def test_a_model_insert_gives_each_row_its_own_uuid
    assert_equal 2, NOTES.insert_many([{ body: "a" }, { body: "b" }])

    ids = NOTES.all.map(&:id)
    assert_equal 2, ids.uniq.size
    ids.each { assert_match UUID_V4, it }
  end

  def test_a_row_wider_than_the_bind_limit_raises_before_any_sql
    PRODUCTS.max_binds = 2
    sqls = sql_during do
      error = assert_raises(ArgumentError) { PRODUCTS.insert_many([{ name: "a", price: 1 }]) }
      assert_equal "an item takes 4 binds, the dialect takes at most 2", error.message
    end

    assert_empty sqls
  end

  def test_an_empty_list_runs_no_sql
    sqls = sql_during do
      assert_equal 0, PRODUCTS.insert_many([])
      assert_equal 0, PRODUCTS.delete_many([])
    end

    assert_empty sqls
  end

  def test_one_multi_row_insert_per_batch_and_a_transaction_around_several
    PRODUCTS.max_binds = TWO_ROW_BINDS
    rows = Array.new(5) { { name: "item #{it}", price: it } }

    sqls = sql_during { assert_equal 5, PRODUCTS.insert_many(rows) }

    assert_equal 3, sqls.count { it.start_with?("INSERT") }
    assert_equal 1, sqls.count { it.start_with?("BEGIN") }
    assert_equal 1, sqls.count { it.start_with?("COMMIT") }
    expected = "INSERT INTO `bulk_products` (`name`, `price`, `created_at`, `updated_at`) " \
               "VALUES (?, ?, ?, ?), (?, ?, ?, ?)"
    assert_includes sqls, expected
    assert_equal 5, PRODUCTS.count
  end

  def test_a_single_batch_runs_one_statement_with_no_transaction
    sqls = sql_during { PRODUCTS.insert_many([{ name: "a", price: 1 }, { name: "b", price: 2 }]) }

    assert_equal 1, sqls.size
    assert sqls.first.start_with?("INSERT")
  end

  def test_a_violation_in_a_later_batch_undoes_the_earlier_ones
    PRODUCTS.max_binds = TWO_ROW_BINDS
    rows = [{ name: "a", price: 1 }, { name: "b", price: 2 }, { name: "c", price: 3 }, { name: "a", price: 4 }]

    error = assert_raises(Boto::Repository::UniqueViolation) { PRODUCTS.insert_many(rows) }

    assert_match(/unique constraint violated/, error.message)
    assert_equal 0, PRODUCTS.count
  end

  def test_inside_an_open_transaction_the_batches_join_it
    PRODUCTS.max_binds = TWO_ROW_BINDS
    rows = Array.new(5) { { name: "item #{it}", price: it } }

    sqls = sql_during do
      assert_raises(BOOM) do
        PRODUCTS.transaction do
          PRODUCTS.insert_many(rows)
          raise BOOM
        end
      end
    end

    assert_equal 1, sqls.count { it.start_with?("BEGIN") }
    assert_equal 0, PRODUCTS.count
  end

  def test_delete_many_counts_each_id_once_and_ignores_missing_ones
    PRODUCTS.insert_many([{ name: "a", price: 1 }, { name: "b", price: 2 }, { name: "c", price: 3 }])

    assert_equal 2, PRODUCTS.delete_many([1, 1, 2, 99])

    assert_equal %w[c], PRODUCTS.all.map(&:name)
  end

  def test_delete_many_runs_one_statement_per_batch
    PRODUCTS.insert_many([{ name: "a", price: 1 }, { name: "b", price: 2 }, { name: "c", price: 3 }])
    PRODUCTS.max_binds = 2

    sqls = sql_during { assert_equal 3, PRODUCTS.delete_many([1, 2, 3]) }

    assert_equal 2, sqls.count { it.start_with?("DELETE") }
    assert_equal 0, PRODUCTS.count
  end

  private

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

class PostgresBulkWritingTest < Minitest::Test
  PRODUCTS = BulkWritingTestShop::PgProductRepository
  NOW = Time.utc(2026, 12, 17, 12)
  TWO_ROW_BINDS = 8

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    @pool.execute("DROP TABLE IF EXISTS bulk_pg_products")
    @pool.execute("CREATE TABLE bulk_pg_products (id SERIAL PRIMARY KEY, name VARCHAR(255) UNIQUE, " \
                  "price INTEGER NOT NULL, created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL)")
    Boto::Database::Connections.register(BulkWritingTestShop, @pool)
    PRODUCTS.prepare!(@pool)
    PRODUCTS.clock = -> { NOW }
  end

  def teardown
    PRODUCTS.clock = nil
    PRODUCTS.max_binds = nil
    Boto::Database::Connections.unregister(BulkWritingTestShop)
    @pool.execute("DROP TABLE IF EXISTS bulk_pg_products")
    @pool.disconnect
  end

  def test_insert_many_in_batches_writes_every_row
    PRODUCTS.max_binds = TWO_ROW_BINDS
    rows = Array.new(5) { { name: "item #{it}", price: it } }

    assert_equal 5, PRODUCTS.insert_many(rows)
    assert_equal 5, PRODUCTS.count
  end

  def test_a_violation_in_a_later_batch_rolls_back_the_whole_write
    PRODUCTS.max_binds = TWO_ROW_BINDS
    rows = [{ name: "a", price: 1 }, { name: "b", price: 2 }, { name: "c", price: 3 }, { name: "a", price: 4 }]

    assert_raises(Boto::Repository::UniqueViolation) { PRODUCTS.insert_many(rows) }
    assert_equal 0, PRODUCTS.count
  end

  def test_delete_many_in_batches_counts_the_rows_deleted
    PRODUCTS.insert_many([{ name: "a", price: 1 }, { name: "b", price: 2 }, { name: "c", price: 3 }])
    PRODUCTS.max_binds = 2

    assert_equal 2, PRODUCTS.delete_many([1, 2, 2, 99])
    assert_equal 1, PRODUCTS.count
  end
end
