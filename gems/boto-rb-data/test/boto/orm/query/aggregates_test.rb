# frozen_string_literal: true

require "test_helper"

# Models of the Repository side: the same table on both databases, one shop per database so each prepares its own.
module SqliteAggregatesShop
  class Sale < Boto::Model
    timestamps false
    field :name, String, max: 50
    field :total, BigDecimal, precision: 10, scale: 2
    field :qty, Integer
    field :rate, Float
    field :placed_at, Time
    field :note, String, max: 20, required: false
  end

  class SaleRepository < Boto::Repository
    entity Sale
    table :aggregate_sales
  end
end

module PostgresAggregatesShop
  class Sale < Boto::Model
    timestamps false
    field :name, String, max: 50
    field :total, BigDecimal, precision: 10, scale: 2
    field :qty, Integer
    field :rate, Float
    field :placed_at, Time
    field :note, String, max: 20, required: false
  end

  class SaleRepository < Boto::Repository
    entity Sale
    table :aggregate_sales
  end
end

SqliteAggregatesShop::Sale.compile!
PostgresAggregatesShop::Sale.compile!

# The same five rows on both databases. Row 5 repeats values of rows 1, 2 and 3, so distinct changes the sums.
module AggregatesContract
  CREATE_SQL = "CREATE TABLE aggregate_sales (id INTEGER PRIMARY KEY, name VARCHAR(50) NOT NULL, " \
               "total NUMERIC(10,2) NOT NULL, qty INTEGER NOT NULL, rate DOUBLE PRECISION NOT NULL, " \
               "placed_at TIMESTAMP NOT NULL, note VARCHAR(20))"
  INSERT_SQL = "INSERT INTO aggregate_sales (id, name, total, qty, rate, placed_at, note) VALUES " \
               "(1, 'ana', '19.99', 2, 1.5, '2026-12-11 10:00:00', 'x'), " \
               "(2, 'ana', '5.00', 4, 2.5, '2026-12-12 11:30:00', NULL), " \
               "(3, 'bia', '7.50', 6, 3.5, '2026-12-13 09:00:00', 'y'), " \
               "(4, 'cy', '3.00', 8, 4.5, '2026-12-14 08:15:00', 'x'), " \
               "(5, 'bia', '5.00', 2, 1.5, '2026-12-15 12:00:00', NULL)"
  ROUNDING = 4
  EARLIEST = Time.utc(2026, 12, 11, 10)
  LATEST = Time.utc(2026, 12, 15, 12)

  def setup_aggregates_table
    @pool.execute("DROP TABLE IF EXISTS aggregate_sales")
    @pool.execute(CREATE_SQL)
    @pool.execute(INSERT_SQL)
    Boto::Database::Connections.register(repo_namespace, @pool)
    repo.prepare!(@pool)
  end

  def teardown_aggregates_table
    Boto::Database::Connections.unregister(repo_namespace)
    @pool.execute("DROP TABLE IF EXISTS aggregate_sales")
    @pool.disconnect
  end

  def sales = @pool.query(:aggregate_sales)

  def builder = repo.send(:shared_instance).query

  def test_sum_of_a_decimal_is_a_bigdecimal
    total = builder.sum(:total)

    assert_kind_of BigDecimal, total
    assert_equal BigDecimal("40.49"), total.round(2)
  end

  def test_sum_of_an_integer_and_a_float
    assert_equal 22, builder.sum(:qty)
    assert_in_delta 13.5, builder.sum(:rate), 0.001
    assert_kind_of Float, builder.sum(:rate)
  end

  def test_average_of_an_integer_is_a_bigdecimal
    average = builder.average(:qty)

    assert_kind_of BigDecimal, average
    assert_equal BigDecimal("4.4"), average.round(1)
  end

  def test_average_of_a_decimal_is_a_bigdecimal
    assert_equal BigDecimal("8.098"), builder.average(:total).round(3)
  end

  def test_average_of_a_float_is_a_float
    assert_kind_of Float, builder.average(:rate)
    assert_in_delta 2.7, builder.average(:rate), 0.001
  end

  def test_minimum_and_maximum_keep_the_field_type
    assert_equal BigDecimal("3"), builder.minimum(:total)
    assert_equal BigDecimal("19.99"), builder.maximum(:total)
    assert_equal 2, builder.minimum(:qty)
    assert_equal 8, builder.maximum(:qty)
    assert_equal EARLIEST, builder.minimum(:placed_at)
    assert_equal LATEST, builder.maximum(:placed_at)
  end

  def test_an_empty_table_gives_the_zero_of_the_type_to_sum_and_nil_to_the_rest
    empty = builder.where(name: "nobody")

    assert_equal BigDecimal("0"), empty.sum(:total)
    assert_equal 0, empty.sum(:qty)
    assert_in_delta 0.0, empty.sum(:rate), 0.001
    assert_nil empty.average(:qty)
    assert_nil empty.minimum(:total)
    assert_nil empty.maximum(:placed_at)
  end

  def test_sum_and_average_refuse_a_text_field_before_any_sql
    assert_raises(ArgumentError) { builder.sum(:name) }
    assert_raises(ArgumentError) { builder.average(:placed_at) }
  end

  def test_minimum_and_maximum_read_a_text_field
    assert_equal "ana", builder.minimum(:name)
    assert_equal "cy", builder.maximum(:name)
  end

  def test_order_limit_and_offset_do_not_change_the_aggregate
    assert_equal builder.sum(:total), builder.order(:total).limit(1).offset(2).sum(:total)
  end

  def test_where_applies_to_the_aggregate
    assert_equal BigDecimal("12.5"), builder.where(name: "bia").sum(:total).round(2)
  end

  def test_distinct_sums_each_value_once
    assert_equal 20, builder.distinct.sum(:qty)
    assert_equal BigDecimal("35.49"), builder.distinct.sum(:total).round(2)
  end

  def test_distinct_average_uses_the_distinct_values
    assert_equal BigDecimal("8.8725"), builder.distinct.average(:total).round(4)
  end

  def test_count_of_a_name_skips_nulls
    assert_equal 3, builder.count(:note)
    assert_equal 5, builder.count(:name)
  end

  def test_distinct_count_of_a_name_counts_its_distinct_non_null_values
    assert_equal 2, builder.distinct.count(:note)
    assert_equal 3, builder.distinct.count(:name)
  end

  def test_count_without_a_name_is_the_row_count
    assert_equal 5, builder.count
    assert_equal 5, builder.distinct.count # the id keeps every row distinct
  end

  def test_the_pool_gives_the_driver_values
    assert_in_delta 40.49, sales.sum(:total), 0.001
    assert_equal 3, sales.count(:note)
    assert_equal 0, sales.where(name: "nobody").sum(:total) # no column type here: the Integer zero
    assert_nil sales.where(name: "nobody").maximum(:total)
  end

  def test_the_pool_refuses_a_column_the_table_does_not_have
    assert_raises(ArgumentError) { sales.sum("qty") }
  end
end

class AggregatesOnSqliteTest < Minitest::Test
  include AggregatesContract

  def setup
    @pool = Boto::Orm.connect(sqlite_url, size: 2)
    setup_aggregates_table
  end

  def teardown = teardown_aggregates_table

  def repo = SqliteAggregatesShop::SaleRepository

  def repo_namespace = SqliteAggregatesShop
end

class AggregatesOnPostgresTest < Minitest::Test
  include AggregatesContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    setup_aggregates_table
  end

  def teardown = teardown_aggregates_table

  def repo = PostgresAggregatesShop::SaleRepository

  def repo_namespace = PostgresAggregatesShop

  # PostgreSQL has no SUM over text: the database refuses it, the pool passes the error on.
  def test_the_pool_lets_the_database_refuse_a_text_sum
    assert_raises(Boto::Orm::Error) { sales.sum(:name) }
  end
end
