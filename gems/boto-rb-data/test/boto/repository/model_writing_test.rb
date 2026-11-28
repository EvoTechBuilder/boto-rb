# frozen_string_literal: true

require "test_helper"
require "sequel"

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
end

ModelWritingShop::Category.compile!(ids: :integer)
ModelWritingShop::Product.compile!(ids: :integer)
ModelWritingShop::Note.compile!(ids: :uuid_v7)
ModelWritingShop::Tag.compile!(ids: :uuid_v4)

class ModelWritingTest < Minitest::Test
  NOW = Time.utc(2026, 11, 27, 12)
  LATER = Time.utc(2026, 11, 27, 13)
  UUID_V7 = /\A\h{8}-\h{4}-7\h{3}-[89ab]\h{3}-\h{12}\z/
  UUID_V4 = /\A\h{8}-\h{4}-4\h{3}-[89ab]\h{3}-\h{12}\z/
  REPOSITORIES = [
    ModelWritingShop::CategoryRepository, ModelWritingShop::ProductRepository,
    ModelWritingShop::NoteRepository, ModelWritingShop::TagRepository
  ].freeze

  def setup
    @now = NOW
    @db = Sequel.sqlite
    @db.run("PRAGMA foreign_keys = ON")
    create_tables
    Boto::Database::Connections.register(ModelWritingShop, @db)
    REPOSITORIES.each { _1.clock = -> { @now } }
  end

  def teardown
    REPOSITORIES.each { _1.clock = nil }
    ModelWritingShop::NoteRepository.id_generator = nil
    Boto::Database::Connections.unregister(ModelWritingShop)
    @db.disconnect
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
    assert_equal 0, @db[:products].count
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

  private

  def create_tables
    @db.create_table(:categories) { primary_key :id; String :name }
    @db.create_table(:products) do
      primary_key :id
      String :name
      column :price, "numeric(10,2)"
      String :meta
      foreign_key :category_id, :categories, null: false
      Time :created_at
      Time :updated_at
    end
    @db.create_table(:notes) do
      String :id, primary_key: true, size: 36
      String :body
      Time :created_at
      Time :updated_at
    end
    @db.create_table(:tags) do
      String :id, primary_key: true, size: 36
      String :label
    end
  end
end
