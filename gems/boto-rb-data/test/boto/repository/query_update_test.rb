# frozen_string_literal: true

require "test_helper"

module QueryUpdateTestShop
  Product = Data.define(:id, :name, :price, :created_at, :updated_at)

  class ProductRepository < Boto::Repository
    entity Product
    table :products

    def reprice(name, price) = query.where(name:).update(price:)
    def bump(id) = query.where(id:).update(price: query[:price] + 1)
    def rename(id, name) = query.where(id:).update(name:)
    def set(id, **values) = query.where(id:).update(**values)
  end
end

class QueryUpdateTest < Minitest::Test
  REPO = QueryUpdateTestShop::ProductRepository
  # UTC on purpose: boto-rb-data stores and reads times in UTC, so a UTC clock round-trips unchanged.
  NOW = Time.utc(2026, 12, 1, 12)
  LATER = Time.utc(2026, 12, 1, 13)
  TABLE = "CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255) UNIQUE, price REAL, " \
          "created_at TIMESTAMP, updated_at TIMESTAMP)"

  def setup
    @now = NOW
    @pool = MemoryPool.open(TABLE)
    Boto::Database::Connections.register(QueryUpdateTestShop, @pool)
    REPO.prepare!(@pool)
    REPO.clock = -> { @now }
    REPO.create(name: "Caneca", price: 10.0)
    REPO.create(name: "Copo", price: 5.0)
  end

  def teardown
    REPO.clock = nil
    Boto::Database::Connections.unregister(QueryUpdateTestShop)
    @pool.disconnect
  end

  def test_update_returns_the_number_of_rows_and_changes_them
    assert_equal 1, REPO.reprice("Caneca", 12.5)
    assert_in_delta(12.5, REPO.find(1).price)
    assert_in_delta(5.0, REPO.find(2).price)
  end

  def test_update_bumps_updated_at_and_keeps_created_at
    @now = LATER
    REPO.reprice("Caneca", 12.5)

    assert_equal NOW, REPO.find(1).created_at
    assert_equal LATER, REPO.find(1).updated_at
  end

  def test_increment_is_atomic_in_the_database
    assert_equal 1, REPO.bump(1)
    assert_in_delta(11.0, REPO.find(1).price)
  end

  def test_no_matching_row_returns_zero
    assert_equal 0, REPO.reprice("Inexistente", 1.0)
  end

  def test_unknown_column_is_refused
    assert_raises(ArgumentError) { REPO.set(1, colour: "azul") }
  end

  def test_managed_fields_are_refused
    %i[id created_at updated_at].each do |field|
      error = assert_raises(ArgumentError) { REPO.set(1, field => 1) }

      assert_equal %(field "#{field}" is managed by the repository), error.message
    end
  end

  def test_unique_violation_becomes_the_repository_error
    error = assert_raises(Boto::Repository::UniqueViolation) { REPO.rename(2, "Caneca") }

    assert_equal "#{QueryUpdateTestShop::Product}: unique constraint violated", error.message
  end
end
