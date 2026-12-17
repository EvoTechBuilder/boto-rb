# frozen_string_literal: true

require "test_helper"

module WritingTestShop
  Product = Data.define(:id, :name, :price, :created_at, :updated_at)
  Item = Data.define(:id, :name, :price)
  Order = Data.define(:id, :product_id)

  class ProductRepository < Boto::Repository
    entity Product
    table :products
  end

  class ItemRepository < Boto::Repository
    entity Item
    table :items
  end

  class OrderRepository < Boto::Repository
    entity Order
    table :orders
  end
end

class WritingTest < Minitest::Test
  PRODUCT_REPO = WritingTestShop::ProductRepository
  ITEM_REPO = WritingTestShop::ItemRepository
  ORDER_REPO = WritingTestShop::OrderRepository
  PRODUCT = WritingTestShop::Product
  # UTC on purpose: boto-rb-data stores and reads times in UTC, so a UTC clock round-trips unchanged.
  NOW = Time.utc(2026, 11, 27, 12)
  LATER = Time.utc(2026, 11, 27, 13)
  class BOOM < StandardError
  end
  TABLES = [
    "CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255) UNIQUE, price REAL, " \
    "created_at TIMESTAMP, updated_at TIMESTAMP)",
    "CREATE TABLE items (id INTEGER PRIMARY KEY, name VARCHAR(255), price REAL)",
    "CREATE TABLE orders (id INTEGER PRIMARY KEY, " \
    "product_id INTEGER NOT NULL REFERENCES products (id))"
  ].freeze

  def setup
    @now = NOW
    @pool = MemoryPool.open(*TABLES)
    Boto::Database::Connections.register(WritingTestShop, @pool)
    [PRODUCT_REPO, ITEM_REPO, ORDER_REPO].each { it.prepare!(@pool) }
    PRODUCT_REPO.clock = -> { @now }
  end

  def teardown
    PRODUCT_REPO.clock = nil
    Boto::Database::Connections.unregister(WritingTestShop)
    @pool.disconnect
  end

  def test_create_returns_the_entity_with_id_and_timestamps
    product = PRODUCT_REPO.create(name: "Caneca", price: 39.9)

    assert_equal PRODUCT.new(id: 1, name: "Caneca", price: 39.9, created_at: NOW, updated_at: NOW), product
  end

  def test_create_without_timestamps_in_the_entity
    item = ITEM_REPO.create(name: "Caneca", price: 39.9)

    assert_equal WritingTestShop::Item.new(id: 1, name: "Caneca", price: 39.9), item
  end

  def test_create_accepts_string_keys
    assert_equal "Caneca", PRODUCT_REPO.create("name" => "Caneca", "price" => 1.0).name
  end

  def test_update_changes_the_row_and_bumps_updated_at
    PRODUCT_REPO.create(name: "Caneca", price: 39.9)
    @now = LATER

    product = PRODUCT_REPO.update(1, price: 29.9)

    assert_in_delta(29.9, product.price)
    assert_equal NOW, product.created_at
    assert_equal LATER, product.updated_at
    assert_in_delta(29.9, PRODUCT_REPO.find(1).price)
  end

  def test_update_of_a_missing_id_returns_nil
    assert_nil PRODUCT_REPO.update(99, price: 1.0)
  end

  def test_update_writes_only_the_names_given_and_reads_the_row_back_on_sqlite
    PRODUCT_REPO.create(name: "Caneca", price: 39.9)

    sqls = sql_during { PRODUCT_REPO.update(1, price: 29.9) }

    assert_equal 2, sqls.size
    assert_match(/price/, sqls.first)
    refute_match(/name/, sqls.first)
  end

  def test_update_without_attributes_returns_the_current_entity_and_changes_nothing
    created = PRODUCT_REPO.create(name: "Caneca", price: 39.9)
    @now = LATER

    assert_equal created, PRODUCT_REPO.update(1)
    assert_equal NOW, PRODUCT_REPO.find(1).updated_at
    assert_nil PRODUCT_REPO.update(99)
  end

  def test_delete_returns_true_when_the_row_existed
    PRODUCT_REPO.create(name: "Caneca", price: 39.9)

    assert PRODUCT_REPO.delete(1)
    refute PRODUCT_REPO.exists?(id: 1)
  end

  def test_delete_returns_false_when_the_row_did_not_exist
    refute PRODUCT_REPO.delete(99)
  end

  def test_create_refuses_managed_fields
    %i[id created_at updated_at].each do |field|
      error = assert_raises(ArgumentError) { PRODUCT_REPO.create(field => 1, name: "x", price: 1.0) }

      assert_equal %(field "#{field}" is managed by the repository), error.message
    end
  end

  def test_update_refuses_managed_fields
    PRODUCT_REPO.create(name: "Caneca", price: 39.9)

    error = assert_raises(ArgumentError) { PRODUCT_REPO.update(1, "id" => 9) }

    assert_equal %(field "id" is managed by the repository), error.message
  end

  def test_create_and_update_refuse_an_unknown_field
    message = %(unknown field "color" for WritingTestShop::Product)
    PRODUCT_REPO.create(name: "Caneca", price: 39.9)

    assert_equal message, assert_raises(ArgumentError) { PRODUCT_REPO.create(name: "x", color: "red") }.message
    assert_equal message, assert_raises(ArgumentError) { PRODUCT_REPO.update(1, color: "red") }.message
  end

  def test_create_with_a_duplicate_unique_field_raises_unique_violation
    PRODUCT_REPO.create(name: "Caneca", price: 39.9)

    error = assert_raises(Boto::Repository::UniqueViolation) { PRODUCT_REPO.create(name: "Caneca", price: 1.0) }

    assert_equal "WritingTestShop::Product: unique constraint violated", error.message
    refute_includes error.message, "Caneca"
    assert_kind_of Boto::Orm::UniqueViolation, error.cause
  end

  def test_update_to_a_duplicate_unique_field_raises_unique_violation
    PRODUCT_REPO.create(name: "Caneca", price: 39.9)
    PRODUCT_REPO.create(name: "Camiseta", price: 49.0)

    assert_raises(Boto::Repository::UniqueViolation) { PRODUCT_REPO.update(2, name: "Caneca") }
  end

  def test_create_with_a_missing_foreign_key_raises_foreign_key_violation
    error = assert_raises(Boto::Repository::ForeignKeyViolation) { ORDER_REPO.create(product_id: 99) }

    assert_equal "WritingTestShop::Order: foreign key constraint violated", error.message
    assert_kind_of Boto::Orm::ForeignKeyViolation, error.cause
  end

  def test_delete_of_a_referenced_row_raises_foreign_key_violation
    PRODUCT_REPO.create(name: "Caneca", price: 39.9)
    ORDER_REPO.create(product_id: 1)

    assert_raises(Boto::Repository::ForeignKeyViolation) { PRODUCT_REPO.delete(1) }
  end

  def test_transaction_commits_the_block
    PRODUCT_REPO.transaction { PRODUCT_REPO.create(name: "Caneca", price: 39.9) }

    assert_equal 1, PRODUCT_REPO.count
  end

  def test_transaction_passes_isolation_to_the_pool
    created = PRODUCT_REPO.transaction(isolation: :serializable) { PRODUCT_REPO.create(name: "Caneca", price: 39.9) }

    assert_equal "Caneca", created.name
    assert_equal 1, PRODUCT_REPO.count
  end

  def test_isolation_inside_a_test_transaction_runs_instead_of_raising
    PRODUCT_REPO.test_transaction do
      PRODUCT_REPO.transaction(isolation: :repeatable_read) { PRODUCT_REPO.create(name: "Caneca", price: 39.9) }

      assert_equal 1, PRODUCT_REPO.count
    end

    assert_equal 0, PRODUCT_REPO.count
  end

  def test_isolation_inside_a_plain_transaction_still_raises
    assert_raises(ArgumentError) do
      PRODUCT_REPO.transaction { PRODUCT_REPO.transaction(isolation: :repeatable_read) { 1 } }
    end
  end

  def test_transaction_refuses_options_other_than_isolation_and_savepoint
    error = assert_raises(ArgumentError) { PRODUCT_REPO.transaction(rollback: :always) { 1 } }

    assert_equal "transaction takes isolation: and savepoint:, got rollback", error.message
    assert_nil Fiber[Boto::Concurrency::TRANSACTION_KEY]
  end

  def test_transaction_rolls_back_and_reraises_on_an_exception
    assert_raises(BOOM) do
      PRODUCT_REPO.transaction do
        PRODUCT_REPO.create(name: "Caneca", price: 39.9)
        raise BOOM
      end
    end

    assert_equal 0, PRODUCT_REPO.count
  end

  def test_transaction_marks_the_fiber_and_restores_the_previous_value
    inside = PRODUCT_REPO.transaction { Fiber[Boto::Concurrency::TRANSACTION_KEY] }

    assert_equal true, inside
    assert_nil Fiber[Boto::Concurrency::TRANSACTION_KEY]
  end

  def test_transaction_restores_the_flag_when_the_block_raises
    assert_raises(BOOM) { PRODUCT_REPO.transaction { raise BOOM } }

    assert_nil Fiber[Boto::Concurrency::TRANSACTION_KEY]
  end

  def test_nested_transaction_keeps_the_flag_until_the_outer_one_ends
    inner_flag = nil
    PRODUCT_REPO.transaction do
      PRODUCT_REPO.transaction { inner_flag = Fiber[Boto::Concurrency::TRANSACTION_KEY] }

      assert_equal true, Fiber[Boto::Concurrency::TRANSACTION_KEY]
    end

    assert_equal true, inner_flag
    assert_nil Fiber[Boto::Concurrency::TRANSACTION_KEY]
  end

  def test_concurrently_inside_a_transaction_raises
    PRODUCT_REPO.transaction do
      assert_raises(Boto::Concurrency::TransactionError) { Boto.concurrently(-> { 1 }) }
    end
  end

  def test_test_transaction_rolls_back_and_returns_the_block_value
    created = PRODUCT_REPO.test_transaction { PRODUCT_REPO.create(name: "Caneca", price: 39.9) }

    assert_equal "Caneca", created.name
    assert_equal 0, PRODUCT_REPO.count
  end

  def test_test_transaction_marks_the_fiber_and_restores_nil
    inside = PRODUCT_REPO.test_transaction { Fiber[Boto::Concurrency::TRANSACTION_KEY] }

    assert_equal Boto::Concurrency::TEST_TRANSACTION, inside
    assert_nil Fiber[Boto::Concurrency::TRANSACTION_KEY]
  end

  def test_test_transaction_restores_the_flag_when_the_block_raises
    assert_raises(BOOM) { PRODUCT_REPO.test_transaction { raise BOOM } }

    assert_nil Fiber[Boto::Concurrency::TRANSACTION_KEY]
  end

  def test_transaction_inside_a_test_transaction_restores_the_test_mark
    inner_flag = nil
    outer_flag = nil
    PRODUCT_REPO.test_transaction do
      PRODUCT_REPO.transaction { inner_flag = Fiber[Boto::Concurrency::TRANSACTION_KEY] }
      outer_flag = Fiber[Boto::Concurrency::TRANSACTION_KEY]
    end

    assert_equal true, inner_flag
    assert_equal Boto::Concurrency::TEST_TRANSACTION, outer_flag
  end

  def test_test_transaction_refuses_to_run_inside_a_transaction
    PRODUCT_REPO.transaction do
      assert_raises(ArgumentError) { PRODUCT_REPO.test_transaction { 1 } }

      assert_equal true, Fiber[Boto::Concurrency::TRANSACTION_KEY]
    end
  end

  def test_test_transaction_refuses_to_run_inside_another_test_transaction
    PRODUCT_REPO.test_transaction do
      assert_raises(ArgumentError) { PRODUCT_REPO.test_transaction { 1 } }

      assert_equal Boto::Concurrency::TEST_TRANSACTION, Fiber[Boto::Concurrency::TRANSACTION_KEY]
    end

    assert_nil Fiber[Boto::Concurrency::TRANSACTION_KEY]
  end

  def test_concurrently_inside_a_test_transaction_raises
    PRODUCT_REPO.test_transaction do
      assert_raises(Boto::Concurrency::TransactionError) { Boto.concurrently(-> { 1 }) }
    end
  end

  def test_quotes_in_values_are_stored_literally
    value = "x' OR '1'='1"
    created = PRODUCT_REPO.create(name: value, price: 1.0)

    assert_equal value, created.name
    updated = PRODUCT_REPO.update(created.id, name: "a'b\"c")

    assert_equal "a'b\"c", updated.name
    assert_equal "a'b\"c", PRODUCT_REPO.find(created.id).name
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
