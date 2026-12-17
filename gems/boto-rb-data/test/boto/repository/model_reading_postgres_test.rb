# frozen_string_literal: true

require "test_helper"

# The reads a PostgreSQL column already guarantees skip the model check: NOT NULL, varchar(n) within max:, numeric(p, s)
# with the same p and s. A column that does not guarantee a field keeps its check.
module PostgresReadChecksShop
  class Item < Boto::Model
    timestamps false
    field :code, String, max: 5
    field :price, BigDecimal, precision: 10, scale: 2
    field :note, String, required: false
  end

  class ItemRepository < Boto::Repository
    entity Item
    table :read_checks_items
  end

  class Title < Boto::Model
    timestamps false
    field :title, String, max: 50
  end

  class TitleRepository < Boto::Repository
    entity Title
    table :read_checks_titles
  end
end

PostgresReadChecksShop::Item.compile!
PostgresReadChecksShop::Title.compile!

class PostgresModelReadingTest < Minitest::Test
  ITEMS = PostgresReadChecksShop::ItemRepository
  TITLES = PostgresReadChecksShop::TitleRepository

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    @pool.execute("DROP TABLE IF EXISTS read_checks_items, read_checks_titles")
    @pool.execute("CREATE TABLE read_checks_items (id SERIAL PRIMARY KEY, code VARCHAR(5) NOT NULL, " \
                  "price NUMERIC(10,2) NOT NULL, note TEXT)")
    @pool.execute("CREATE TABLE read_checks_titles (id SERIAL PRIMARY KEY, title VARCHAR(50))")
    Boto::Database::Connections.register(PostgresReadChecksShop, @pool)
    [ITEMS, TITLES].each { it.prepare!(@pool) }
  end

  def teardown
    Boto::Database::Connections.unregister(PostgresReadChecksShop)
    @pool.execute("DROP TABLE IF EXISTS read_checks_items, read_checks_titles")
    @pool.disconnect
  end

  # Every field is trusted here, so the read builds the model without a single Check.value.
  def test_a_table_that_guarantees_every_field_runs_no_check_per_row
    @pool.execute("INSERT INTO read_checks_items (code, price) VALUES ('abc', 9.5)")

    item = without_field_checks { ITEMS.find(1) }

    assert_equal "abc", item.code
    assert_equal BigDecimal("9.5"), item.price
    assert_nil item.note
  end

  # Raises if a read reaches Check.value; the original method comes back even when the block fails.
  def without_field_checks
    original = Boto::Model::Check.method(:value)
    Boto::Model::Check.define_singleton_method(:value) { |*| raise "a guaranteed field was checked" }
    yield
  ensure
    Boto::Model::Check.define_singleton_method(:value, original)
  end

  # title is required but its column accepts NULL, so the read keeps the check and names the row.
  def test_a_null_in_a_required_field_over_a_nullable_column_raises_with_the_id
    @pool.execute("INSERT INTO read_checks_titles (title) VALUES (NULL)")

    error = assert_raises(Boto::Model::Invalid) { TITLES.find(1) }

    assert_includes error.message, "PostgresReadChecksShop::TitleRepository (id 1)"
    assert_includes error.message, "title is required"
  end
end
