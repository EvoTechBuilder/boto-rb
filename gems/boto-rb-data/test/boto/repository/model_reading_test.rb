# frozen_string_literal: true

require "test_helper"

module ModelReadingShop
  class Category < Boto::Model
    timestamps false
    field :name, String
  end

  class Product < Boto::Model
    timestamps false
    field :name, String
    field :price, BigDecimal
    field :code, Boto::Uuid
    field :meta, Boto::Json
    field :released_at, Date
    field :published_at, Time
    field :active, Boto::Boolean
    belongs_to :category
  end

  class CategoryRepository < Boto::Repository
    entity Category
    table :categories
  end

  class ProductRepository < Boto::Repository
    entity Product
    table :products
  end

  class Item < Boto::Model
    timestamps false
    field :code, String, max: 5
    field :qty, Integer
  end

  class ItemRepository < Boto::Repository
    entity Item
    table :items
  end
end

ModelReadingShop::Category.compile!
ModelReadingShop::Product.compile!
ModelReadingShop::Item.compile!

# The columns are text or integers on purpose: SQLite hands back what the column stores, and the mapper has to turn
# it into the model's types.
class ModelReadingTest < Minitest::Test
  PRODUCTS = ModelReadingShop::ProductRepository
  ITEMS = ModelReadingShop::ItemRepository
  DOM_CODE = "01a22441-c06c-77b1-bf8b-421584f66992"

  def setup
    @pool = MemoryPool.open(
      "CREATE TABLE categories (id INTEGER PRIMARY KEY, name VARCHAR(255))",
      "CREATE TABLE items (id INTEGER PRIMARY KEY, code VARCHAR(5) NOT NULL, qty INTEGER NOT NULL)",
      "CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255), price VARCHAR(255), " \
      "code VARCHAR(36), meta VARCHAR(255), released_at VARCHAR(255), published_at VARCHAR(255), " \
      "active INTEGER, category_id INTEGER)",
      "INSERT INTO categories (name) VALUES ('Livros')",
      "INSERT INTO products (name, price, code, meta, released_at, published_at, active, category_id) " \
      "VALUES ('Dom', '39.90', '#{DOM_CODE}', '{\"pages\":300}', '2026-11-27', '2026-11-27 12:00:00', 1, 1)",
      "INSERT INTO products (name, price, code, meta, released_at, published_at, active, category_id) " \
      "VALUES ('Caneca', '9.5', '#{DOM_CODE}', '[1,2]', '2026-11-28', '2026-11-28 08:30:00', 0, 1)"
    )
    Boto::Database::Connections.register(ModelReadingShop, @pool)
    [ModelReadingShop::CategoryRepository, PRODUCTS, ITEMS].each { it.prepare!(@pool) }
  end

  def teardown
    Boto::Database::Connections.unregister(ModelReadingShop)
    @pool.disconnect
  end

  def test_find_converts_each_column_to_the_model_type
    product = PRODUCTS.find(1)

    assert_instance_of ModelReadingShop::Product, product
    assert_equal BigDecimal("39.9"), product.price
    assert_equal DOM_CODE, product.code
    assert_equal({ "pages" => 300 }, product.meta)
    assert_equal Date.new(2026, 11, 27), product.released_at
    assert_equal Time.local(2026, 11, 27, 12), product.published_at
    assert_equal true, product.active
    assert_equal false, PRODUCTS.find(2).active
  end

  def test_find_returns_nil_for_a_missing_id
    assert_nil PRODUCTS.find(99)
  end

  def test_all_and_where_return_models_ordered_by_id
    assert_equal %w[Dom Caneca], PRODUCTS.all.map(&:name)
    assert_equal %w[Caneca], PRODUCTS.where(name: "Caneca").map(&:name)
  end

  def test_find_by_a_field_returns_the_model
    assert_equal 1, PRODUCTS.find_by_name("Dom").id
    assert_nil PRODUCTS.find_by_name("Nada")
  end

  def test_a_row_that_fails_the_model_raises_invalid_with_the_repository_and_id
    @pool.execute("INSERT INTO products (name, price, code, meta, released_at, published_at, active, category_id) " \
                  "VALUES (NULL, '1.0', '#{DOM_CODE}', '{}', '2026-11-27', '2026-11-27 12:00:00', 1, 1)")

    error = assert_raises(Boto::Model::Invalid) { PRODUCTS.find(3) }

    assert_includes error.message, "ModelReadingShop::ProductRepository (id 3)"
    assert_includes error.message, "name is required"
  end

  def test_a_model_read_from_a_valid_row_keeps_its_values
    @pool.execute("INSERT INTO items (code, qty) VALUES ('abc', 3)")

    item = ITEMS.find(1)

    assert_equal "abc", item.code
    assert_equal 3, item.qty
    assert_equal({ id: 1, code: "abc", qty: 3 }, item.to_h)
  end

  # SQLite keeps the text of an integer column, so the read must check the type: the database would not.
  def test_text_in_an_integer_column_raises_with_the_id
    @pool.execute("INSERT INTO items (code, qty) VALUES ('abc', 'muitos')")

    error = assert_raises(Boto::Model::Invalid) { ITEMS.find(1) }

    assert_includes error.message, "ModelReadingShop::ItemRepository (id 1)"
    assert_includes error.message, "qty"
  end

  # SQLite ignores the length of a varchar, so a longer string written by SQL reaches the read: max: must check it.
  def test_a_string_longer_than_max_written_outside_the_model_raises_with_the_id
    @pool.execute("INSERT INTO items (code, qty) VALUES ('abcdefgh', 1)")

    error = assert_raises(Boto::Model::Invalid) { ITEMS.find(1) }

    assert_includes error.message, "ModelReadingShop::ItemRepository (id 1)"
    assert_includes error.message, "code"
  end
end
