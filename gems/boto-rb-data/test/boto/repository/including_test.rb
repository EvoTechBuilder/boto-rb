# frozen_string_literal: true

require "test_helper"
require "sequel"

# A library: models without repositories, stored by the project that references it.
module IncludingCatalog
  class Item < Boto::Model
    timestamps false
    field :name, String
  end
end

module IncludingShop
  class Category < Boto::Model
    timestamps false
    field :name, String
    has_many :products
  end

  class Product < Boto::Model
    timestamps false
    field :name, String
    belongs_to :category
  end

  # Shelf has no repository on purpose: a belongs_to to it must fail with a message that names the missing one.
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

  class Order < Boto::Model
    timestamps false
    field :quantity, Integer
    belongs_to :item, model: "IncludingCatalog::Item"
  end

  class ItemRepository < Boto::Repository
    entity IncludingCatalog::Item
    table :items
  end

  class OrderRepository < Boto::Repository
    entity Order
    table :orders
  end

  Pair = Data.define(:id, :name)

  class PairRepository < Boto::Repository
    entity Pair
    table :pairs
  end
end

IncludingShop::Category.compile!
IncludingShop::Product.compile!
IncludingShop::Shelf.compile!
IncludingShop::Book.compile!
IncludingCatalog::Item.compile!
IncludingShop::Order.compile!

class IncludingTest < Minitest::Test
  CATEGORIES = IncludingShop::CategoryRepository
  PRODUCTS = IncludingShop::ProductRepository

  def setup
    @db = Sequel.sqlite
    @db.create_table(:categories) { primary_key :id; String :name }
    @db.create_table(:products) do
      primary_key :id
      String :name
      foreign_key :category_id, :categories, null: false
    end
    @db.create_table(:books) do
      primary_key :id
      String :title
      Integer :shelf_id
    end
    @db.create_table(:pairs) { primary_key :id; String :name }
    @db.create_table(:items) { primary_key :id; String :name }
    @db.create_table(:orders) do
      primary_key :id
      Integer :quantity
      foreign_key :item_id, :items, null: false
    end
    @db[:categories].multi_insert([{ name: "Livros" }, { name: "Revistas" }, { name: "Vazia" }])
    @db[:products].multi_insert([
                                  { name: "Dom", category_id: 1 },
                                  { name: "Caneca", category_id: 2 },
                                  { name: "Ulisses", category_id: 1 }
                                ])
    Boto::Database::Connections.register(IncludingShop, @db)
  end

  def teardown
    Boto::Database::Connections.unregister(IncludingShop)
    @db.disconnect
  end

  def test_belongs_to_loads_the_targets_in_one_extra_query
    products = nil

    assert_equal 2, count_queries { products = PRODUCTS.all(includes: :category) }
    assert_equal %w[Livros Revistas Livros], products.map { _1.category.name }
  end

  def test_has_many_loads_the_children_grouped_per_parent_in_one_extra_query
    categories = nil

    assert_equal 2, count_queries { categories = CATEGORIES.all(includes: :products) }
    assert_equal %w[Dom Ulisses], categories.first.products.map(&:name)
    assert_equal %w[Caneca], categories[1].products.map(&:name)
    assert_empty categories[2].products
  end

  def test_find_find_by_and_where_accept_includes
    assert_equal "Livros", PRODUCTS.find(1, includes: :category).category.name
    assert_equal "Revistas", PRODUCTS.find_by_name("Caneca", includes: :category).category.name
    assert_equal %w[Revistas], PRODUCTS.where(name: "Caneca", includes: :category).map { _1.category.name }
    assert_equal 2, CATEGORIES.find!(1, includes: :products).products.size
  end

  def test_a_list_with_no_names_or_no_rows_runs_no_relationship_query
    assert_equal 1, count_queries { PRODUCTS.all(includes: []) }
    assert_equal 1, count_queries { PRODUCTS.where(name: "Nada", includes: :category) }
  end

  def test_a_relationship_that_was_not_loaded_raises
    product = PRODUCTS.find(1)

    assert_raises(Boto::Model::NotLoadedError) { product.category }
  end

  def test_an_unknown_name_is_an_argument_error
    error = assert_raises(ArgumentError) { PRODUCTS.all(includes: :nope) }

    assert_equal %(unknown association "nope" for IncludingShop::Product), error.message
  end

  def test_a_data_repository_refuses_includes
    error = assert_raises(ArgumentError) { IncludingShop::PairRepository.all(includes: :shelf) }

    assert_includes error.message, "unknown association"
  end

  def test_a_model_of_a_referenced_project_is_read_by_the_repository_of_the_project_that_stores_it
    @db[:items].insert(name: "Caneca")
    @db[:orders].insert(quantity: 2, item_id: 1)

    order = IncludingShop::OrderRepository.find(1, includes: :item)

    assert_equal "Caneca", order.item.name
    assert_equal IncludingShop::ItemRepository,
                 Boto::Repository::Mapping::ModelLookup.find(IncludingCatalog::Item, from: IncludingShop::Order)
    assert_nil Boto::Repository::Mapping::ModelLookup.find(IncludingCatalog::Item)
  end

  # boto check boots each app in one process, and each boot reloads the library: same name, another class object.
  def test_a_reloaded_model_of_a_referenced_project_still_finds_its_repository
    reloaded = Class.new(Boto::Model) { def self.name = "IncludingCatalog::Item" }

    assert_equal IncludingShop::ItemRepository,
                 Boto::Repository::Mapping::ModelLookup.find(reloaded, from: IncludingShop::Order)
  end

  def test_a_belongs_to_without_a_repository_names_the_missing_one
    @db[:books].insert(title: "Dom", shelf_id: 1)

    error = assert_raises(Boto::Repository::MissingDeclarationError) do
      IncludingShop::BookRepository.all(includes: :shelf)
    end

    assert_equal "IncludingShop::Shelf has no repository; declare IncludingShop::ShelfRepository with `entity " \
                 "IncludingShop::Shelf`", error.message
  end

  # Sequel writes each statement to its loggers through info, so a counter with that one method is enough.
  class QueryCounter
    attr_reader :count

    def initialize
      @count = 0
    end

    def info(message)
      @count += 1 if message.include?("SELECT")
    end
  end

  private

  def count_queries
    counter = QueryCounter.new
    @db.loggers << counter
    yield
    counter.count
  ensure
    @db.loggers.delete(counter)
  end
end
