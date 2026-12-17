# frozen_string_literal: true

require "test_helper"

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

    def self.named_with_category(name) = query.where(name: name).order(:id).all(includes: :category)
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
    @pool = MemoryPool.open(
      "CREATE TABLE categories (id INTEGER PRIMARY KEY, name VARCHAR(255))",
      "CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255), " \
      "category_id INTEGER NOT NULL REFERENCES categories (id))",
      "CREATE TABLE books (id INTEGER PRIMARY KEY, title VARCHAR(255), shelf_id INTEGER)",
      "CREATE TABLE pairs (id INTEGER PRIMARY KEY, name VARCHAR(255))",
      "CREATE TABLE items (id INTEGER PRIMARY KEY, name VARCHAR(255))",
      "CREATE TABLE orders (id INTEGER PRIMARY KEY, quantity INTEGER, " \
      "item_id INTEGER NOT NULL REFERENCES items (id))",
      "INSERT INTO categories (name) VALUES ('Livros'), ('Revistas'), ('Vazia')",
      "INSERT INTO products (name, category_id) VALUES ('Dom', 1), ('Caneca', 2), ('Ulisses', 1)"
    )
    Boto::Database::Connections.register(IncludingShop, @pool)
    [CATEGORIES, PRODUCTS, IncludingShop::PairRepository, IncludingShop::BookRepository,
     IncludingShop::OrderRepository, IncludingShop::ItemRepository].each { it.prepare!(@pool) }
  end

  def teardown
    Boto::Database::Connections.unregister(IncludingShop)
    @pool.disconnect
  end

  def test_belongs_to_loads_the_targets_in_one_extra_query
    products = nil

    assert_equal 2, count_queries { products = PRODUCTS.all(includes: :category) }
    assert_equal %w[Livros Revistas Livros], products.map { it.category.name }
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
    assert_equal %w[Revistas], PRODUCTS.where(name: "Caneca", includes: :category).map { it.category.name }
    assert_equal 2, CATEGORIES.find!(1, includes: :products).products.size
  end

  def test_the_builder_takes_includes_on_its_finals
    products = PRODUCTS.named_with_category("Caneca")

    assert_equal %w[Revistas], products.map { it.category.name }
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
    @pool.execute("INSERT INTO items (name) VALUES ('Caneca')")
    @pool.execute("INSERT INTO orders (quantity, item_id) VALUES (2, 1)")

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
    @pool.execute("INSERT INTO books (title, shelf_id) VALUES ('Dom', 1)")

    error = assert_raises(Boto::Repository::MissingDeclarationError) do
      IncludingShop::BookRepository.all(includes: :shelf)
    end

    assert_equal "IncludingShop::Shelf has no repository; declare IncludingShop::ShelfRepository with `entity " \
                 "IncludingShop::Shelf`", error.message
  end

  def test_the_includes_step_joins_the_call_and_a_repeated_name_loads_once
    assert_equal 2, count_queries { builder.includes(:category).all(includes: %i[category category]) }
    assert_equal %w[Livros Revistas Livros], builder.includes(:category).order(:id).all.map { it.category.name }
  end

  def test_the_includes_step_works_on_first_and_last
    assert_equal "Livros", builder.includes(:category).order(:id).first.category.name
    assert_equal "Livros", builder.includes(:category).order(:id).last.category.name
    assert_equal "Livros", builder.order(:id).last(includes: :category).category.name
  end

  def test_an_unknown_name_in_the_includes_step_raises_on_the_final
    error = assert_raises(ArgumentError) { builder.includes(:nope).all }

    assert_equal %(unknown association "nope" for IncludingShop::Product), error.message
  end

  def test_the_includes_step_raises_on_the_pool
    error = assert_raises(ArgumentError) { @pool.query(:products).includes(:category) }

    assert_includes error.message, "Repository"
  end

  private

  def builder = PRODUCTS.send(:shared_instance).query

  # The pool reports each statement once it runs; the reads are the SELECTs.
  def count_queries
    count = 0
    handle = @pool.instrument { |sql, _seconds| count += 1 if sql.include?("SELECT") }
    yield
    count
  ensure
    @pool.unsubscribe(handle)
  end
end
