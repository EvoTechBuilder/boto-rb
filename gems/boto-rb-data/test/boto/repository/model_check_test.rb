# frozen_string_literal: true

require "test_helper"
require "sequel"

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
    @db = Sequel.sqlite
    @db.create_table(:categories) { primary_key :id; String :name }
    @db.create_table(:products) do
      primary_key :id
      String :name
      column :price, "numeric(10,2)"
      Integer :category_id
    end
  end

  def teardown
    @db.disconnect
  end

  def test_check_passes_when_each_column_has_a_compatible_type
    assert_nil PRODUCTS.check!(@db)
  end

  def test_check_names_a_column_whose_type_the_model_cannot_hold
    @db.run("DROP TABLE products")
    @db.create_table(:products) do
      primary_key :id
      String :name
      String :price
      Integer :category_id
    end

    error = assert_raises(Boto::Repository::SchemaMismatch) { PRODUCTS.check!(@db) }

    assert_equal %(ModelCheckShop::ProductRepository: column "price" of ModelCheckShop::Product must be ) +
                 "decimal, but table products has varchar(255)", error.message
  end

  def test_check_names_a_missing_column
    @db.run("DROP TABLE products")
    @db.create_table(:products) { primary_key :id; String :name; Integer :category_id }

    error = assert_raises(Boto::Repository::SchemaMismatch) { PRODUCTS.check!(@db) }

    assert_equal %(ModelCheckShop::ProductRepository: column "price" of ModelCheckShop::Product is missing in ) +
                 "table products", error.message
  end

  def test_check_names_the_repository_a_belongs_to_needs
    @db.create_table(:books) { primary_key :id; String :title; Integer :shelf_id }

    error = assert_raises(Boto::Repository::SchemaMismatch) { ModelCheckShop::BookRepository.check!(@db) }

    assert_equal "ModelCheckShop::BookRepository: ModelCheckShop::Book.shelf needs the repository " \
                 "ModelCheckShop::ShelfRepository", error.message
  end
end
