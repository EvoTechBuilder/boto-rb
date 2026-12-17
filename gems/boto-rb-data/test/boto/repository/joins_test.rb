# frozen_string_literal: true

require "test_helper"

# Joins of a Repository query: a relation name builds the ON from its key, a repository class is the general form.
module JoinsShop
  class Customer < Boto::Model
    timestamps false
    field :name, String
    field :city, String
    field :credit, BigDecimal
  end

  class Order < Boto::Model
    timestamps false
    field :code, String
    field :total, BigDecimal
    field :placed_at, Time
    belongs_to :customer
    has_many :items
  end

  class Item < Boto::Model
    timestamps false
    field :sku, String
    field :quantity, Integer
    field :added_at, Time
    belongs_to :order
  end

  class CustomerRepository < Boto::Repository
    entity Customer
    table :join_customers
  end

  class ItemRepository < Boto::Repository
    entity Item
    table :join_items
  end

  class OrderRepository < Boto::Repository
    entity Order
    table :join_orders

    def self.from_city(city) = query.joins(:customer).where(query[:customer, :city] == city).order(:id).all

    def self.with_item_quantity(quantity)
      query.joins(:items).where(query[:items, :quantity] == quantity).order(:id).all
    end

    def self.distinct_with_item_quantity(quantity)
      query.joins(:items).where(query[:items, :quantity] == quantity).distinct.order(:id).all
    end

    def self.without_items = query.left_joins(:items).where(query[:items, :id].null).order(:id).all

    def self.by_buyer_name(name)
      query.joins(CustomerRepository, as: :buyer, on: query[:customer_id] == query[:buyer, :id])
           .where(query[:buyer, :name] == name).order(:id).all
    end

    def self.with_customer_column(member)
      query.joins(:customer).where(query[:customer, member] == 1).order(:id).all
    end

    def self.first_from_city(city) = query.joins(:customer).where(query[:customer, :city] == city).order(:id).first
    def self.last_from_city(city) = query.joins(:customer).where(query[:customer, :city] == city).order(:id).last

    def self.buyer_names
      query.joins(CustomerRepository, as: :buyer, on: query[:customer_id] == query[:buyer, :id])
           .order(:id).values(:id, %i[buyer name])
    end

    def self.totals_by_city = query.joins(:customer).group(%i[customer city]).sum(:total)
    def self.customer_credits = query.joins(:customer).order(:id).values(%i[customer credit])
    def self.latest_item_time = query.joins(:items).maximum(%i[items added_at])
  end
end

JoinsShop::Customer.compile!
JoinsShop::Order.compile!
JoinsShop::Item.compile!

module JoinsCases
  CUSTOMERS = JoinsShop::CustomerRepository
  ORDERS = JoinsShop::OrderRepository
  ITEMS = JoinsShop::ItemRepository
  SCHEMA = [
    "CREATE TABLE join_customers (id INTEGER PRIMARY KEY, name VARCHAR(255), city VARCHAR(255), " \
    "credit NUMERIC(10, 2))",
    "CREATE TABLE join_orders (id INTEGER PRIMARY KEY, code VARCHAR(255), total NUMERIC(10, 2), " \
    "customer_id INTEGER, placed_at TIMESTAMP)",
    "CREATE TABLE join_items (id INTEGER PRIMARY KEY, order_id INTEGER, sku VARCHAR(20), quantity INTEGER, " \
    "added_at TIMESTAMP)"
  ].freeze
  ROWS = [
    "INSERT INTO join_customers (id, name, city, credit) VALUES (1, 'Ana', 'Recife', 100.50), " \
    "(2, 'Bruno', 'Lisboa', 20.25)",
    "INSERT INTO join_orders (id, code, total, customer_id, placed_at) VALUES " \
    "(1, 'O-1', 50.00, 1, '2026-12-01 10:00:00'), (2, 'O-2', 30.00, 2, '2026-12-02 10:00:00'), " \
    "(3, 'O-3', 10.00, 1, '2026-12-03 10:00:00')",
    "INSERT INTO join_items (id, order_id, sku, quantity, added_at) VALUES " \
    "(1, 1, 'A', 2, '2026-12-05 09:00:00'), (2, 1, 'B', 2, '2026-12-06 09:00:00'), " \
    "(3, 2, 'C', 1, '2026-12-07 09:00:00')"
  ].freeze
  DROP = "DROP TABLE IF EXISTS join_items, join_orders, join_customers"

  def setup
    @pool = open_pool
    Boto::Database::Connections.register(JoinsShop, @pool)
    [CUSTOMERS, ORDERS, ITEMS].each { it.prepare!(@pool) }
  end

  def teardown
    Boto::Database::Connections.unregister(JoinsShop)
    close_pool
  end

  def test_joins_by_relation_filter_on_the_related_column
    assert_equal [1, 3], ORDERS.from_city("Recife").map(&:id)
  end

  def test_joins_return_entities_of_the_repository
    orders = ORDERS.from_city("Recife")

    assert(orders.all?(JoinsShop::Order))
    assert_equal %w[O-1 O-3], orders.map(&:code)
  end

  def test_has_many_joins_repeat_the_row_and_distinct_merges_it
    assert_equal [1, 1], ORDERS.with_item_quantity(2).map(&:id)
    assert_equal [1], ORDERS.distinct_with_item_quantity(2).map(&:id)
  end

  def test_left_joins_find_the_orphans_with_null
    assert_equal [3], ORDERS.without_items.map(&:id)
  end

  def test_general_form_takes_a_repository_and_its_on
    assert_equal [1, 3], ORDERS.by_buyer_name("Ana").map(&:id)
  end

  def test_general_form_names_its_joined_columns_in_values
    assert_equal [[1, "Ana"], [2, "Bruno"], [3, "Ana"]], ORDERS.buyer_names
  end

  def test_relation_that_is_not_an_association_raises_before_sql
    error = assert_raises(ArgumentError) { ORDERS.__send__(:query).joins(:nope) }

    assert_includes error.message, "nope"
  end

  def test_joined_column_that_the_repository_does_not_declare_raises
    error = assert_raises(ArgumentError) { ORDERS.with_customer_column(:nope) }

    assert_includes error.message, "nope"
  end

  def test_joined_column_in_values_is_decoded_by_its_repository
    assert_equal [BigDecimal("100.5"), BigDecimal("20.25"), BigDecimal("100.5")], ORDERS.customer_credits
  end

  def test_group_by_joined_column_decodes_the_group_and_the_sum
    assert_equal({ "Recife" => BigDecimal("60"), "Lisboa" => BigDecimal("30") }, ORDERS.totals_by_city)
  end

  def test_maximum_of_a_joined_time_is_decoded
    assert_equal Time.utc(2026, 12, 7, 9), ORDERS.latest_item_time.getutc
  end

  def test_first_and_last_return_the_main_entity
    assert_equal 1, ORDERS.first_from_city("Recife").id
    assert_equal 3, ORDERS.last_from_city("Recife").id
  end

  def test_right_joins_refuse_all_and_still_count
    query = ORDERS.__send__(:query).right_joins(:items)

    assert_raises(ArgumentError) { query.all }
    assert_equal 3, query.count
  end
end

class RepositorySqliteJoinsTest < Minitest::Test
  include JoinsCases

  def open_pool = MemoryPool.open(*JoinsCases::SCHEMA, *JoinsCases::ROWS)

  def close_pool = @pool.disconnect

  def test_sql_of_a_relation_join_uses_the_key_and_the_alias
    query = ORDERS.__send__(:query)
    sql, binds = query.joins(:customer).where(query[:customer, :city] == "Recife").to_sql

    assert_equal ["Recife"], binds
    assert_match(/INNER JOIN `join_customers` AS `customer` ON `join_orders`.`customer_id` = `customer`.`id`/, sql)
    assert_match(/WHERE `customer`.`city` = \?/, sql)
  end
end

class RepositoryPostgresJoinsTest < Minitest::Test
  include JoinsCases

  def open_pool
    pool = Boto::Orm.connect(postgres_url_or_skip, size: 2)
    pool.execute(JoinsCases::DROP)
    JoinsCases::SCHEMA.each { pool.execute(it) }
    JoinsCases::ROWS.each { pool.execute(it) }
    pool
  end

  def close_pool
    @pool.execute(JoinsCases::DROP)
    @pool.disconnect
  end
end
