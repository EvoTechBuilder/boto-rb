# frozen_string_literal: true

require "test_helper"

# Models of the Repository side, one shop per database so each prepares its own.
module SqliteGroupedShop
  class Sale < Boto::Model
    timestamps false
    field :status, String, max: 20
    field :customer_id, Integer
    field :total, BigDecimal, precision: 10, scale: 2
    field :qty, Integer
    field :rate, Float
    field :placed_at, Time
  end

  class SaleRepository < Boto::Repository
    entity Sale
    table :grouped_sales
  end
end

module PostgresGroupedShop
  class Sale < Boto::Model
    timestamps false
    field :status, String, max: 20
    field :customer_id, Integer
    field :total, BigDecimal, precision: 10, scale: 2
    field :qty, Integer
    field :rate, Float
    field :placed_at, Time
  end

  class SaleRepository < Boto::Repository
    entity Sale
    table :grouped_sales
  end
end

SqliteGroupedShop::Sale.compile!
PostgresGroupedShop::Sale.compile!

# Five rows on both databases. Per status: new has 2 rows (sum 30, average 15), paid has 3 (sum 120, average 40).
# Per status and customer: (new, 1) 1 row, (new, 2) 1 row, (paid, 1) 2 rows (sum 70), (paid, 2) 1 row (sum 50).
module GroupedContract
  CREATE_SQL = "CREATE TABLE grouped_sales (id INTEGER PRIMARY KEY, status VARCHAR(20) NOT NULL, " \
               "customer_id INTEGER NOT NULL, total NUMERIC(10,2) NOT NULL, qty INTEGER NOT NULL, " \
               "rate DOUBLE PRECISION NOT NULL, placed_at TIMESTAMP NOT NULL)"
  INSERT_SQL = "INSERT INTO grouped_sales (id, status, customer_id, total, qty, rate, placed_at) VALUES " \
               "(1, 'new', 1, '10.00', 1, 1.0, '2026-12-11 10:00:00'), " \
               "(2, 'new', 2, '20.00', 2, 2.0, '2026-12-12 11:30:00'), " \
               "(3, 'paid', 1, '30.00', 3, 3.0, '2026-12-13 09:00:00'), " \
               "(4, 'paid', 1, '40.00', 4, 4.0, '2026-12-14 08:15:00'), " \
               "(5, 'paid', 2, '50.00', 5, 5.0, '2026-12-15 12:00:00')"
  EARLIEST_NEW = Time.utc(2026, 12, 11, 10)

  def setup_grouped_table
    @pool.execute("DROP TABLE IF EXISTS grouped_sales")
    @pool.execute(CREATE_SQL)
    @pool.execute(INSERT_SQL)
    Boto::Database::Connections.register(repo_namespace, @pool)
    repo.prepare!(@pool)
  end

  def teardown_grouped_table
    Boto::Database::Connections.unregister(repo_namespace)
    @pool.execute("DROP TABLE IF EXISTS grouped_sales")
    @pool.disconnect
  end

  def sales = @pool.query(:grouped_sales)

  def builder = repo.send(:shared_instance).query

  def quoted(name) = @pool.dialect.quote(name)

  def test_count_per_one_group_name
    assert_equal({ "new" => 2, "paid" => 3 }, builder.group(:status).count)
  end

  def test_count_per_two_group_names_has_array_keys
    expected = { ["new", 1] => 1, ["new", 2] => 1, ["paid", 1] => 2, ["paid", 2] => 1 }

    assert_equal expected, builder.group(:status, :customer_id).count
  end

  def test_count_of_a_name_per_group_skips_nulls
    assert_equal({ "new" => 2, "paid" => 3 }, builder.group(:status).count(:total))
  end

  def test_sum_and_average_per_group_keep_the_decimal_type
    sums = builder.group(:status).sum(:total)
    averages = builder.group(:status).average(:total)

    assert_equal BigDecimal("30"), sums["new"]
    assert_equal BigDecimal("120"), sums["paid"]
    assert_kind_of BigDecimal, averages["paid"]
    assert_equal BigDecimal("40"), averages["paid"]
  end

  def test_average_per_group_of_a_float_is_a_float
    averages = builder.group(:status).average(:rate)

    assert_kind_of Float, averages["new"]
    assert_in_delta 1.5, averages["new"], 0.001
    assert_in_delta 4.0, averages["paid"], 0.001
  end

  def test_minimum_and_maximum_per_group_keep_the_field_type
    assert_equal BigDecimal("30"), builder.group(:status).minimum(:total)["paid"]
    assert_equal BigDecimal("50"), builder.group(:status).maximum(:total)["paid"]
    assert_equal EARLIEST_NEW, builder.group(:status).minimum(:placed_at)["new"]
  end

  def test_the_pool_gives_the_driver_values_per_group
    sums = sales.group(:status).sum(:total)

    assert_equal %w[new paid], sums.keys.sort
    assert_in_delta 30, sums["new"], 0.001
    assert_equal({ "new" => 2, "paid" => 3 }, sales.group(:status).count)
  end

  def test_having_on_the_sum
    assert_equal({ "paid" => 3 }, builder.group(:status).having(builder[:total].sum > 100).count)
  end

  def test_having_on_the_average
    assert_equal({ "paid" => 3 }, builder.group(:status).having(builder[:total].average > 20).count)
  end

  def test_having_on_the_minimum
    assert_equal({ "paid" => 3 }, builder.group(:status).having(builder[:total].minimum > 15).count)
  end

  def test_having_on_the_maximum
    assert_equal({ "new" => 2 }, builder.group(:status).having(builder[:total].maximum < 25).count)
  end

  def test_having_on_the_count
    assert_equal({ "paid" => 3 }, builder.group(:status).having(builder[:total].count > 2).count)
  end

  def test_having_with_in_on_an_aggregate
    assert_equal({ "new" => 2 }, builder.group(:status).having(builder[:total].count.in([2])).count)
  end

  def test_two_havings_are_anded
    grouped = builder.group(:status)

    assert_equal({ "paid" => 3 }, grouped.having(builder[:total].sum > 100).having(builder[:total].count > 2).count)
    assert_empty grouped.having(builder[:total].sum > 100).having(builder[:total].count > 5).count
  end

  def test_order_by_an_aggregate_in_both_directions
    grouped = builder.group(:status)

    assert_equal %w[paid new], grouped.order(builder[:total].sum.desc).sum(:total).keys
    assert_equal %w[new paid], grouped.order(builder[:total].sum.asc).sum(:total).keys
  end

  def test_order_and_limit_by_an_aggregate_keep_the_top_groups
    top = builder.group(:status, :customer_id).order(builder[:total].sum.desc).limit(2).sum(:total)

    assert_equal [["paid", 1], ["paid", 2]], top.keys
  end

  def test_values_after_group_are_the_distinct_groups
    assert_equal %w[new paid], builder.group(:status).order(:status).values(:status)
    expected = [["new", 1], ["new", 2], ["paid", 1], ["paid", 2]]

    grouped = builder.group(:status, :customer_id).order(:status, :customer_id)

    assert_equal expected, grouped.values(:status, :customer_id)
  end

  def test_values_after_group_refuse_a_column_outside_the_group
    assert_raises(ArgumentError) { builder.group(:status).values(:customer_id) }
  end

  def test_entity_finals_and_includes_refuse_a_group
    grouped = builder.group(:status)

    assert_raises(ArgumentError) { grouped.all }
    assert_raises(ArgumentError) { grouped.first }
    assert_raises(ArgumentError) { grouped.last }
    assert_raises(ArgumentError) { grouped.includes(:anything) }
    assert_raises(ArgumentError) { builder.includes(:anything).group(:status) }
  end

  def test_delete_update_and_exists_refuse_a_group
    grouped = builder.group(:status)

    assert_raises(ArgumentError) { grouped.delete }
    assert_raises(ArgumentError) { grouped.update(total: 1) }
    assert_raises(ArgumentError) { grouped.exists? }
  end

  def test_having_without_a_group_is_refused
    assert_raises(ArgumentError) { builder.having(builder[:total].sum > 1) }
  end

  def test_having_takes_only_a_condition
    assert_raises(ArgumentError) { builder.group(:status).having(builder[:total].sum) }
  end

  def test_group_needs_at_least_one_name
    assert_raises(ArgumentError) { builder.group }
  end

  def test_the_having_value_is_a_bind_not_sql
    sql, binds = builder.group(:status).having(builder[:total].sum > 100).to_sql

    refute_includes sql, "100"
    assert_includes binds, 100
  end

  def test_grouped_sum_sql_has_group_by_and_having
    query = sales.group(:status).having(sales[:total].sum > 100)
    sql, binds = query.aggregate_sql(:sum, :total)
    expected = "SELECT #{quoted(:status)}, SUM(#{quoted(:total)}) FROM #{quoted(:grouped_sales)} " \
               "GROUP BY #{quoted(:status)} HAVING SUM(#{quoted(:total)}) > #{sales.dialect.placeholder(1)}"

    assert_equal expected, sql
    assert_equal [100], binds
  end

  def test_grouped_count_without_a_name_is_count_star
    sql, = sales.group(:status).aggregate_sql(:count, nil)

    assert_equal "SELECT #{quoted(:status)}, COUNT(*) FROM #{quoted(:grouped_sales)} GROUP BY #{quoted(:status)}", sql
  end
end

class GroupedOnSqliteTest < Minitest::Test
  include GroupedContract

  def setup
    @pool = Boto::Orm.connect(sqlite_url, size: 2)
    setup_grouped_table
  end

  def teardown = teardown_grouped_table

  def repo = SqliteGroupedShop::SaleRepository

  def repo_namespace = SqliteGroupedShop
end

class GroupedOnPostgresTest < Minitest::Test
  include GroupedContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    setup_grouped_table
  end

  def teardown = teardown_grouped_table

  def repo = PostgresGroupedShop::SaleRepository

  def repo_namespace = PostgresGroupedShop
end
