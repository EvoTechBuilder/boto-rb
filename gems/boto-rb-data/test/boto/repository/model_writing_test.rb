# frozen_string_literal: true

require "test_helper"

module ModelWritingShop
  class Category < Boto::Model
    timestamps false
    field :name, String
  end

  class Product < Boto::Model
    field :name, String
    field :price, BigDecimal
    field :meta, Boto::Json, required: false
    belongs_to :category
  end

  class Note < Boto::Model
    field :body, String
  end

  class Tag < Boto::Model
    timestamps false
    field :label, String
  end

  class CategoryRepository < Boto::Repository
    entity Category
    table :categories
  end

  class ProductRepository < Boto::Repository
    entity Product
    table :products
  end

  class NoteRepository < Boto::Repository
    entity Note
    table :notes
  end

  class TagRepository < Boto::Repository
    entity Tag
    table :tags
  end

  class Badge < Boto::Model
    timestamps false
    field :code, String, max: 3
  end

  class BadgeRepository < Boto::Repository
    entity Badge
    table :badges
  end
end

ModelWritingShop::Category.compile!(ids: :integer)
ModelWritingShop::Product.compile!(ids: :integer)
ModelWritingShop::Note.compile!(ids: :uuid_v7)
ModelWritingShop::Tag.compile!(ids: :uuid_v4)
ModelWritingShop::Badge.compile!(ids: :integer)

class ModelWritingTest < Minitest::Test
  NOW = Time.utc(2026, 11, 27, 12)
  LATER = Time.utc(2026, 11, 27, 13)
  UUID_V7 = /\A\h{8}-\h{4}-7\h{3}-[89ab]\h{3}-\h{12}\z/
  UUID_V4 = /\A\h{8}-\h{4}-4\h{3}-[89ab]\h{3}-\h{12}\z/
  REPOSITORIES = [
    ModelWritingShop::CategoryRepository, ModelWritingShop::ProductRepository,
    ModelWritingShop::NoteRepository, ModelWritingShop::TagRepository, ModelWritingShop::BadgeRepository
  ].freeze

  TABLES = [
    "CREATE TABLE badges (id INTEGER PRIMARY KEY, code VARCHAR(3))",
    "CREATE TABLE categories (id INTEGER PRIMARY KEY, name VARCHAR(255))",
    "CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255), price NUMERIC(10,2), " \
    "meta VARCHAR(255), category_id INTEGER NOT NULL REFERENCES categories (id), " \
    "created_at TIMESTAMP, updated_at TIMESTAMP)",
    "CREATE TABLE notes (id VARCHAR(36) PRIMARY KEY, body VARCHAR(255), created_at TIMESTAMP, updated_at TIMESTAMP)",
    "CREATE TABLE tags (id VARCHAR(36) PRIMARY KEY, label VARCHAR(255))"
  ].freeze

  def setup
    @now = NOW
    @pool = MemoryPool.open(*TABLES)
    Boto::Database::Connections.register(ModelWritingShop, @pool)
    REPOSITORIES.each { it.prepare!(@pool) }
    REPOSITORIES.each { it.clock = -> { @now } }
  end

  def teardown
    REPOSITORIES.each { it.clock = nil }
    ModelWritingShop::NoteRepository.id_generator = nil
    Boto::Database::Connections.unregister(ModelWritingShop)
    @pool.disconnect
  end

  def test_create_with_an_integer_id_takes_the_id_from_the_database
    category = ModelWritingShop::CategoryRepository.create(name: "Livros")

    assert_instance_of ModelWritingShop::Category, category
    assert_equal 1, category.id
  end

  def test_create_with_a_category_object_fills_the_foreign_key_and_the_timestamps
    category = ModelWritingShop::CategoryRepository.create(name: "Livros")

    product = ModelWritingShop::ProductRepository.create(name: "Dom", price: BigDecimal("39.9"),
                                                         meta: { "pages" => 300 }, category: category)

    assert_equal 1, product.id
    assert_equal category.id, product.category_id
    assert_equal NOW, product.created_at
    assert_equal NOW, product.updated_at
    assert_equal({ "pages" => 300 }, ModelWritingShop::ProductRepository.find(1).meta)
  end

  def test_create_with_a_uuid_v7_id_generates_a_version_7_id
    note = ModelWritingShop::NoteRepository.create(body: "Oi")

    assert_match UUID_V7, note.id
    assert_equal "Oi", ModelWritingShop::NoteRepository.find(note.id).body
  end

  def test_create_uses_the_id_generator_injected_in_the_repository
    ModelWritingShop::NoteRepository.id_generator = -> { "01a22441-c06c-77b1-bf8b-421584f66992" }

    note = ModelWritingShop::NoteRepository.create(body: "Oi")

    assert_equal "01a22441-c06c-77b1-bf8b-421584f66992", note.id
  end

  def test_create_with_a_uuid_v4_id_generates_a_version_4_id
    tag = ModelWritingShop::TagRepository.create(label: "ruby")

    assert_match UUID_V4, tag.id
  end

  def test_create_with_an_invalid_model_raises_before_the_insert
    error = assert_raises(Boto::Model::Invalid) do
      ModelWritingShop::ProductRepository.create(price: "39.9")
    end

    assert_includes error.message, "name is required"
    assert_includes error.message, "price must be a BigDecimal"
    assert_equal 0, @pool.select("SELECT COUNT(*) FROM products").first.first
  end

  def test_create_refuses_managed_fields
    error = assert_raises(ArgumentError) do
      ModelWritingShop::CategoryRepository.create(id: 9, name: "Livros")
    end

    assert_equal %(field "id" is managed by the repository), error.message
  end

  def test_update_validates_then_bumps_updated_at
    category = ModelWritingShop::CategoryRepository.create(name: "Livros")
    product = ModelWritingShop::ProductRepository.create(name: "Dom", price: BigDecimal("39.9"), category: category)
    @now = LATER

    updated = ModelWritingShop::ProductRepository.update(product.id, price: BigDecimal("29.9"))

    assert_equal BigDecimal("29.9"), updated.price
    assert_equal NOW, updated.created_at
    assert_equal LATER, updated.updated_at
    assert_equal BigDecimal("29.9"), ModelWritingShop::ProductRepository.find(product.id).price
  end

  def test_update_with_an_invalid_value_leaves_the_row_alone
    category = ModelWritingShop::CategoryRepository.create(name: "Livros")
    ModelWritingShop::ProductRepository.create(name: "Dom", price: BigDecimal("39.9"), category: category)

    assert_raises(Boto::Model::Invalid) { ModelWritingShop::ProductRepository.update(1, price: "29.9") }

    assert_equal BigDecimal("39.9"), ModelWritingShop::ProductRepository.find(1).price
  end

  def test_update_of_a_missing_id_returns_nil
    assert_nil ModelWritingShop::ProductRepository.update(99, name: "Nada")
  end

  def test_update_refuses_managed_fields
    category = ModelWritingShop::CategoryRepository.create(name: "Livros")
    ModelWritingShop::ProductRepository.create(name: "Dom", price: BigDecimal("39.9"), category: category)

    assert_raises(ArgumentError) { ModelWritingShop::ProductRepository.update(1, created_at: LATER) }
  end

  def test_update_refuses_an_unknown_name_before_any_statement
    seed_product

    sqls = sql_during do
      error = assert_raises(Boto::Model::Invalid) { ModelWritingShop::ProductRepository.update(1, colour: "red") }
      assert_includes error.message, "colour is not a field"
    end

    assert_empty sqls
  end

  def test_update_checks_a_type_before_any_statement
    seed_product

    sqls = sql_during do
      assert_raises(Boto::Model::Invalid) { ModelWritingShop::ProductRepository.update(1, price: "29.9") }
    end

    assert_empty sqls
  end

  def test_update_checks_the_restrictions_of_the_names_given
    ModelWritingShop::BadgeRepository.create(code: "ok")

    sqls = sql_during do
      error = assert_raises(Boto::Model::Invalid) { ModelWritingShop::BadgeRepository.update(1, code: "toolong") }
      assert_includes error.message, "code"
    end

    assert_empty sqls
  end

  def test_update_refuses_nil_in_a_required_name
    seed_product

    error = assert_raises(Boto::Model::Invalid) { ModelWritingShop::ProductRepository.update(1, name: nil) }

    assert_includes error.message, "name is required"
  end

  def test_update_writes_only_the_names_given_and_updated_at
    seed_product

    sqls = sql_during { ModelWritingShop::ProductRepository.update(1, name: "Novo") }
    update_sql = sqls.find { it.start_with?("UPDATE") }

    assert_match(/updated_at/, update_sql)
    assert_match(/name/, update_sql)
    refute_match(/price|meta|category_id|created_at/, update_sql)
  end

  def test_update_of_a_model_takes_two_statements_on_sqlite
    seed_product

    assert_equal 2, sql_during { ModelWritingShop::ProductRepository.update(1, name: "Novo") }.size
  end

  def test_update_with_a_category_object_fills_the_foreign_key
    seed_product
    other = ModelWritingShop::CategoryRepository.create(name: "Revistas")

    updated = ModelWritingShop::ProductRepository.update(1, category: other)

    assert_equal other.id, updated.category_id
    assert_equal other.id, ModelWritingShop::ProductRepository.find(1).category_id
  end

  def test_update_with_a_category_that_does_not_match_the_foreign_key_raises
    seed_product
    other = ModelWritingShop::CategoryRepository.create(name: "Revistas")

    error = assert_raises(Boto::Model::Invalid) do
      ModelWritingShop::ProductRepository.update(1, category: other, category_id: 99)
    end

    assert_includes error.message, "does not match category"
  end

  # Two updates of different names from a stale read: the second one does not write back what it did not change.
  def test_updates_of_different_names_keep_both
    seed_product
    stale = ModelWritingShop::ProductRepository.find(1)

    ModelWritingShop::ProductRepository.update(1, name: "Dom Casmurro")
    ModelWritingShop::ProductRepository.update(1, meta: { "pages" => 300 })

    product = ModelWritingShop::ProductRepository.find(1)
    assert_equal "Dom Casmurro", product.name
    assert_equal({ "pages" => 300 }, product.meta)
    assert_equal "Dom", stale.name
  end

  def test_update_without_names_returns_the_current_record
    seed_product

    assert_equal ModelWritingShop::ProductRepository.find(1), ModelWritingShop::ProductRepository.update(1)
  end

  private

  def seed_product
    category = ModelWritingShop::CategoryRepository.create(name: "Livros")
    ModelWritingShop::ProductRepository.create(name: "Dom", price: BigDecimal("39.9"), category: category)
  end

  # The SQL the pool runs inside the block, in order: an update that raises before the database leaves it empty.
  def sql_during
    sqls = []
    handle = @pool.instrument { |sql, _seconds| sqls << sql }
    yield
    sqls
  ensure
    @pool.unsubscribe(handle)
  end
end
