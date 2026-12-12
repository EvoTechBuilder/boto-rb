# frozen_string_literal: true

require "test_helper"

module ModelCheckShop
  class Category < Boto::Model
    timestamps false
    field :name, String
  end

  class Product < Boto::Model
    timestamps false
    field :name, String
    field :price, BigDecimal
    belongs_to :category
  end

  # Shelf has no repository, so the belongs_to in Book must be reported at boot.
  class Shelf < Boto::Model
    timestamps false
    field :label, String
  end

  class Book < Boto::Model
    timestamps false
    field :title, String
    belongs_to :shelf
  end

  class CategoryRepository < Boto::Repository
    entity Category
    table :categories
  end

  class ProductRepository < Boto::Repository
    entity Product
    table :products
  end

  class BookRepository < Boto::Repository
    entity Book
    table :books
  end
end

ModelCheckShop::Category.compile!
ModelCheckShop::Product.compile!
ModelCheckShop::Shelf.compile!
ModelCheckShop::Book.compile!

class ModelCheckTest < Minitest::Test
  PRODUCTS = ModelCheckShop::ProductRepository

  def setup
    @pool = MemoryPool.open(
      "CREATE TABLE categories (id INTEGER PRIMARY KEY, name VARCHAR(255))",
      "CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255), price NUMERIC(10,2), " \
      "category_id INTEGER)"
    )
  end

  def teardown
    @pool.disconnect
  end

  def test_check_passes_when_each_column_has_a_compatible_type
    assert_nil PRODUCTS.check!(@pool)
  end

  def test_check_names_a_column_whose_type_the_model_cannot_hold
    @pool.execute("DROP TABLE products")
    @pool.execute("CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255), price VARCHAR(255), " \
                  "category_id INTEGER)")

    error = assert_raises(Boto::Repository::SchemaMismatch) { PRODUCTS.check!(@pool) }

    assert_equal %(ModelCheckShop::ProductRepository: column "price" of ModelCheckShop::Product must be ) +
                 "decimal, but table products has varchar(255)", error.message
  end

  def test_check_names_a_missing_column
    @pool.execute("DROP TABLE products")
    @pool.execute("CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255), category_id INTEGER)")

    error = assert_raises(Boto::Repository::SchemaMismatch) { PRODUCTS.check!(@pool) }

    assert_equal %(ModelCheckShop::ProductRepository: column "price" of ModelCheckShop::Product is missing in ) +
                 "table products", error.message
  end

  def test_check_names_the_repository_a_belongs_to_needs
    @pool.execute("CREATE TABLE books (id INTEGER PRIMARY KEY, title VARCHAR(255), shelf_id INTEGER)")

    error = assert_raises(Boto::Repository::SchemaMismatch) { ModelCheckShop::BookRepository.check!(@pool) }

    assert_equal "ModelCheckShop::BookRepository: ModelCheckShop::Book.shelf needs the repository " \
                 "ModelCheckShop::ShelfRepository", error.message
  end
end
