# frozen_string_literal: true

require "test_helper"

# The same three tables on both databases: orders 13 has no customer (an orphan on the left), customer 3 has no
# order (an orphan on the right), and item 102 belongs to order 12.
module JoinsContract
  # One statement per table: SQLite does not take a list in DROP TABLE.
  DROP_SQL = %w[items orders customers].map { "DROP TABLE IF EXISTS #{it}" }.freeze
  CREATE_SQL = [
    "CREATE TABLE customers (id INTEGER PRIMARY KEY, name VARCHAR(20) NOT NULL)",
    "CREATE TABLE orders (id INTEGER PRIMARY KEY, customer_id INTEGER, total INTEGER NOT NULL)",
    "CREATE TABLE items (id INTEGER PRIMARY KEY, order_id INTEGER, sku VARCHAR(10) NOT NULL)"
  ].freeze
  INSERT_SQL = [
    "INSERT INTO customers (id, name) VALUES (1, 'ana'), (2, 'bia'), (3, 'caio')",
    "INSERT INTO orders (id, customer_id, total) VALUES (10, 1, 100), (11, 1, 50), (12, 2, 70), (13, NULL, 20)",
    "INSERT INTO items (id, order_id, sku) VALUES (100, 10, 'a'), (101, 10, 'b'), (102, 12, 'c')"
  ].freeze

  def setup
    @pool = Boto::Orm.connect(url)
    DROP_SQL.each { @pool.execute(it) }
    CREATE_SQL.each { @pool.execute(it) }
    INSERT_SQL.each { @pool.execute(it) }
    @orders = @pool.query(:orders)
    @on_customer = @orders[:customer_id] == @orders[:customers, :id]
  end

  def teardown
    DROP_SQL.each { @pool.execute(it) }
    @pool.disconnect
  end

  def test_inner_join_keeps_only_matched_orders
    assert_equal [10, 11, 12], @orders.joins(:customers, on: @on_customer).order(:id).values(:id)
  end

  def test_left_join_keeps_the_order_without_customer
    assert_equal [10, 11, 12, 13], @orders.left_joins(:customers, on: @on_customer).order(:id).values(:id)
  end

  def test_right_join_keeps_the_customer_without_order
    assert_equal [1, 1, 2, 3], @orders.right_joins(:customers, on: @on_customer).values(%i[customers id]).sort
  end

  def test_full_join_keeps_both_orphans
    query = @orders.full_joins(:customers, on: @on_customer)
    assert_equal 5, query.count
    assert_equal [10, 11, 12, 13], query.values(:id).compact.sort
    assert_equal 1, query.values(:id).count(nil)
  end

  def test_cross_join_is_the_product
    assert_equal 12, @orders.cross_joins(:customers).count
  end

  def test_auto_join_needs_as_and_compares_the_table_with_itself
    same_customer = @orders[:customer_id] == @orders[:original, :customer_id]
    assert_equal 5, @orders.joins(:orders, as: :original, on: same_customer).count
  end

  def test_on_can_use_the_alias_of_an_earlier_join
    items_on = (@orders[:id] == @orders[:items, :order_id]) & @orders[:customers, :id].not_null
    query = @orders.joins(:customers, on: @on_customer).left_joins(:items, on: items_on)
    assert_equal 4, query.count
    assert_equal %w[a b c], query.values(%i[items sku]).compact.sort
  end

  def test_left_join_with_null_finds_the_orphans
    assert_equal [13], @orders.left_joins(:customers, on: @on_customer).where(@orders[:customers, :id].null).values(:id)
  end

  def test_joined_column_in_where_values_and_order
    query = @orders.joins(:customers, on: @on_customer).where(@orders[:customers, :name] == "ana")
    assert_equal [11, 10], query.order(@orders[:customers, :name].asc, @orders[:id].desc).values(:id)
  end

  def test_joined_column_in_group_and_aggregates
    query = @orders.joins(:customers, on: @on_customer)
    assert_equal({ "ana" => 150, "bia" => 70 }, query.group(%i[customers name]).sum(%i[orders total]))
    assert_equal 3, query.count(%i[customers id])
  end

  def test_same_column_name_on_both_tables_is_not_ambiguous
    assert_equal [1, 1, 2], @orders.joins(:customers, on: @on_customer).order(:id).values(%i[customers id]).first(3)
  end

  def test_joins_run_in_the_order_of_the_steps
    items_on = @orders[:id] == @orders[:items, :order_id]
    query = @orders.joins(:customers, on: @on_customer).left_joins(:items, on: items_on)
    assert_equal 4, query.count
  end

  def test_on_that_names_a_later_join_is_refused_when_compiled
    query = @orders.joins(:customers, on: @orders[:customers, :id] == @orders[:items, :order_id])
                   .left_joins(:items, on: @orders[:id] == @orders[:items, :order_id])
    assert_raises(ArgumentError) { query.count }
  end

  def test_alias_of_a_table_not_joined_is_refused
    assert_raises(ArgumentError) { @orders.where(@orders[:ghost, :id] == 1).count }
  end

  def test_column_object_is_refused_as_a_name
    assert_raises(ArgumentError) { @orders.values(@orders[:id]) }
  end

  def test_join_without_on_is_refused
    assert_raises(ArgumentError) { @orders.joins(:customers) }
  end

  def test_cross_join_with_on_is_refused
    assert_raises(ArgumentError) { @orders.cross_joins(:customers, on: @on_customer) }
  end

  def test_repeated_name_is_refused
    assert_raises(ArgumentError) { @orders.joins(:orders, on: @on_customer) }
    assert_raises(ArgumentError) { @orders.joins(:customers, as: :orders, on: @on_customer) }
  end

  def test_delete_with_a_join_is_refused_before_sql
    query = @orders.joins(:customers, on: @on_customer)
    assert_raises(ArgumentError) { query.delete }
    assert_equal 4, @orders.count
  end

  def test_sqlite_refuses_outer_joins_of_an_old_library_before_sql
    old = Boto::Orm::Dialects::Sqlite.new(version: "3.38.5")
    query = Boto::Orm::Query.new(table: :orders, dialect: old)
    assert_raises(Boto::Orm::Unsupported) { query.right_joins(:customers, on: query[:id] == query[:customers, :id]) }
    assert_raises(Boto::Orm::Unsupported) { query.full_joins(:customers, on: query[:id] == query[:customers, :id]) }
  end

  def test_sqlite_allows_outer_joins_from_3_39_and_inner_joins_always
    old = Boto::Orm::Dialects::Sqlite.new(version: "3.38.5")
    query = Boto::Orm::Query.new(table: :orders, dialect: old)
    assert_equal 1, query.joins(:customers, on: query[:id] == query[:customers, :id]).clauses.joins.size
    current = Boto::Orm::Query.new(table: :orders, dialect: Boto::Orm::Dialects::Sqlite.new(version: "3.39.0"))
    assert_equal 1, current.right_joins(:customers, on: current[:id] == current[:customers, :id]).clauses.joins.size
  end

  def test_sqlite_without_a_known_version_refuses_outer_joins
    unknown = Boto::Orm::Query.new(table: :orders, dialect: Boto::Orm::Dialects::Sqlite::INSTANCE)
    assert_raises(Boto::Orm::Unsupported) do
      unknown.full_joins(:customers, on: unknown[:id] == unknown[:customers, :id])
    end
  end
end

class SqliteJoinsTest < Minitest::Test
  include JoinsContract

  def url = sqlite_url
end

class PostgresJoinsTest < Minitest::Test
  include JoinsContract

  def url = postgres_url_or_skip
end

# The SQL of the joins, read without a database: SQLite takes ? and PostgreSQL $n.
class JoinsSqlTest < Minitest::Test
  SQLITE = Boto::Orm::Dialects::Sqlite.new(version: "3.39.0")
  POSTGRES = Boto::Orm::Dialects::Postgres::INSTANCE

  def test_inner_join_with_where_is_qualified_on_both_databases
    assert_equal [join_sql("?").tr('"', "`"), [50]], build(SQLITE).to_sql
    assert_equal [join_sql("$1"), [50]], build(POSTGRES).to_sql
  end

  def test_join_with_as_names_the_table_by_its_alias
    query = Boto::Orm::Query.new(table: :orders, dialect: SQLITE)
    sql = query.joins(:customers, as: :c, on: query[:customer_id] == query[:c, :id]).to_sql.first
    assert_equal "SELECT `orders`.* FROM `orders` INNER JOIN `customers` AS `c` ON `orders`.`customer_id` = `c`.`id`",
                 sql
  end

  private

  def build(dialect)
    query = Boto::Orm::Query.new(table: :orders, dialect: dialect)
    query.joins(:customers, on: query[:customer_id] == query[:customers, :id]).where(query[:total] > 50)
  end

  def join_sql(placeholder)
    'SELECT "orders".* FROM "orders" INNER JOIN "customers" ON "orders"."customer_id" = "customers"."id" ' \
      "WHERE \"orders\".\"total\" > #{placeholder}"
  end
end
