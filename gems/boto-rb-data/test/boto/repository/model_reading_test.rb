# frozen_string_literal: true

require "test_helper"
require "sequel"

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
end

ModelReadingShop::Category.compile!
ModelReadingShop::Product.compile!

# The columns are text or integers on purpose: SQLite hands back what the column stores, and the mapper has to turn
# it into the model's types.
class ModelReadingTest < Minitest::Test
  PRODUCTS = ModelReadingShop::ProductRepository
  DOM_CODE = "01a22441-c06c-77b1-bf8b-421584f66992"

  def setup
    @db = Sequel.sqlite
    @db.create_table(:categories) { primary_key :id; String :name }
    @db.create_table(:products) do
      primary_key :id
      String :name
      String :price
      String :code, size: 36
      String :meta
      String :released_at
      String :published_at
      Integer :active
      Integer :category_id
    end
    @db[:categories].insert(name: "Livros")
    @db[:products].insert(name: "Dom", price: "39.90", code: DOM_CODE, meta: '{"pages":300}',
                          released_at: "2026-11-27", published_at: "2026-11-27 12:00:00", active: 1, category_id: 1)
    @db[:products].insert(name: "Caneca", price: "9.5", code: DOM_CODE, meta: "[1,2]",
                          released_at: "2026-11-28", published_at: "2026-11-28 08:30:00", active: 0, category_id: 1)
    Boto::Database::Connections.register(ModelReadingShop, @db)
  end

  def teardown
    Boto::Database::Connections.unregister(ModelReadingShop)
    @db.disconnect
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
    @db[:products].insert(name: nil, price: "1.0", code: DOM_CODE, meta: "{}", released_at: "2026-11-27",
                          published_at: "2026-11-27 12:00:00", active: 1, category_id: 1)

    error = assert_raises(Boto::Model::Invalid) { PRODUCTS.find(3) }

    assert_includes error.message, "ModelReadingShop::ProductRepository (id 3)"
    assert_includes error.message, "name is required"
  end
end
