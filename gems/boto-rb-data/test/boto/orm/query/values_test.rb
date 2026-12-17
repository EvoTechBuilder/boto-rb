# frozen_string_literal: true

require "test_helper"

# Models of the Repository side: the same table on both databases, one shop per database so each prepares its own.
module SqliteValuesShop
  class Sale < Boto::Model
    timestamps false
    field :name, String, max: 50
    field :total, BigDecimal, precision: 10, scale: 2
    field :placed_at, Time
  end

  class SaleRepository < Boto::Repository
    entity Sale
    table :values_sales
  end
end

module PostgresValuesShop
  class Sale < Boto::Model
    timestamps false
    field :name, String, max: 50
    field :total, BigDecimal, precision: 10, scale: 2
    field :placed_at, Time
  end

  class SaleRepository < Boto::Repository
    entity Sale
    table :values_sales
  end
end

SqliteValuesShop::Sale.compile!
PostgresValuesShop::Sale.compile!

# The rows are the same on both databases; the values() of a query reads them, the pool raw and the Repository decoded.
module ValuesContract
  CREATE_SQL = "CREATE TABLE values_sales (id INTEGER PRIMARY KEY, name VARCHAR(50) NOT NULL, " \
               "total NUMERIC(10,2) NOT NULL, placed_at TIMESTAMP NOT NULL)"
  INSERT_SQL = "INSERT INTO values_sales (id, name, total, placed_at) VALUES " \
               "(1, 'ana', '19.99', '2026-12-11 10:00:00'), (2, 'ana', '5.00', '2026-12-12 11:30:00'), " \
               "(3, 'bia', '7.50', '2026-12-13 09:00:00'), (4, 'cy', '3.00', '2026-12-14 08:15:00')"
  IDS = [1, 2, 3, 4].freeze

  def setup_values_table
    @pool.execute("DROP TABLE IF EXISTS values_sales")
    @pool.execute(CREATE_SQL)
    @pool.execute(INSERT_SQL)
    Boto::Database::Connections.register(repo_namespace, @pool)
    repo.prepare!(@pool)
  end

  def teardown_values_table
    Boto::Database::Connections.unregister(repo_namespace)
    @pool.execute("DROP TABLE IF EXISTS values_sales")
    @pool.disconnect
  end

  def sales = @pool.query(:values_sales)

  def builder = repo.send(:shared_instance).query

  def test_one_name_gives_a_flat_array
    assert_equal IDS, sales.order(:id).values(:id)
  end

  def test_several_names_give_one_array_per_row
    assert_equal [[1, "ana"], [2, "ana"]], sales.order(:id).limit(2).values(:id, :name)
  end

  def test_where_order_and_limit_apply_to_the_values
    assert_equal [1], sales.where(name: "ana").order(:id).limit(1).values(:id)
  end

  def test_a_previous_select_is_ignored
    assert_equal IDS, sales.select(:name).order(:id).values(:id)
  end

  def test_no_names_raises_argument_error
    assert_raises(ArgumentError) { sales.values }
  end

  def test_a_name_that_is_not_a_symbol_raises_argument_error
    assert_raises(ArgumentError) { sales.values("id") }
  end

  def test_distinct_values_are_the_distinct_names
    assert_equal %w[ana bia cy], sales.distinct.values(:name).sort
  end

  def test_distinct_count_of_a_selected_column_counts_its_distinct_values
    assert_equal 3, sales.select(:name).distinct.count
  end

  def test_distinct_count_of_the_entity_counts_its_rows
    assert_equal IDS.size, sales.distinct.count
  end

  def test_the_repository_decodes_a_decimal_like_all
    builder_values = builder.order(:id).values(:total)

    assert_equal IDS.map { repo.find!(it).total }, builder_values
  end

  def test_the_repository_decodes_a_time_like_all
    assert_equal repo.find!(2).placed_at, builder.where(name: "ana").order(:id).values(:placed_at).last
  end

  def test_the_repository_decodes_several_names_per_row
    assert_equal [1, repo.find!(1).placed_at], builder.order(:id).limit(1).values(:id, :placed_at).first
  end

  def test_the_repository_reads_a_partial_select_without_refusing_it
    assert_equal IDS, builder.select(:name).order(:id).values(:id)
    assert_raises(ArgumentError) { builder.select(:name).all }
  end

  def test_the_repository_refuses_a_member_it_does_not_declare
    assert_raises(ArgumentError) { builder.values(:missing) }
  end

  def test_the_repository_distinct_values_and_count
    assert_equal %w[ana bia cy], builder.distinct.values(:name).sort
    assert_equal 3, builder.select(:name).distinct.count
    assert_equal IDS.size, builder.distinct.all.size
  end
end

class ValuesOnSqliteTest < Minitest::Test
  include ValuesContract

  def setup
    @pool = Boto::Orm.connect(sqlite_url, size: 2)
    setup_values_table
  end

  def teardown = teardown_values_table

  def repo = SqliteValuesShop::SaleRepository

  def repo_namespace = SqliteValuesShop

  def test_the_pool_gives_the_driver_values
    assert_equal [19.99, 5.0, 7.5, 3.0], sales.order(:id).values(:total).map(&:to_f)
  end
end

class ValuesOnPostgresTest < Minitest::Test
  include ValuesContract

  def setup
    @pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    setup_values_table
  end

  def teardown = teardown_values_table

  def repo = PostgresValuesShop::SaleRepository

  def repo_namespace = PostgresValuesShop

  def test_the_pool_gives_the_driver_values
    assert_equal [19.99, 5.0, 7.5, 3.0], sales.order(:id).values(:total).map(&:to_f)
  end

  # SQLite reads a double-quoted name that no column has as a string literal, so only PostgreSQL refuses it here.
  def test_a_column_the_table_does_not_have_raises_an_orm_error
    assert_raises(Boto::Orm::Error) { sales.values(:missing) }
  end
end
