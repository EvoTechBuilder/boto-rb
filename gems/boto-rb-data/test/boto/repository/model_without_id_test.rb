# frozen_string_literal: true

require "test_helper"

module WithoutIdShop
  class Product < Boto::Model
    timestamps false
    field :name, String
  end

  class Tag < Boto::Model
    timestamps false
    field :label, String
  end

  class ProductTag < Boto::Model
    id false
    timestamps false
    belongs_to :product
    belongs_to :tag
  end

  class ProductRepository < Boto::Repository
    entity Product
    table :products
  end

  class TagRepository < Boto::Repository
    entity Tag
    table :tags
  end

  class ProductTagRepository < Boto::Repository
    entity ProductTag
    table :product_tags
  end
end

WithoutIdShop::Product.compile!
WithoutIdShop::Tag.compile!
WithoutIdShop::ProductTag.compile!

class ModelWithoutIdTest < Minitest::Test
  LINK = WithoutIdShop::ProductTagRepository

  TABLES = [
    "CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255))",
    "CREATE TABLE tags (id INTEGER PRIMARY KEY, label VARCHAR(255))",
    "CREATE TABLE product_tags (product_id INTEGER NOT NULL REFERENCES products (id), " \
    "tag_id INTEGER NOT NULL REFERENCES tags (id), PRIMARY KEY (product_id, tag_id))"
  ].freeze

  def setup
    @pool = MemoryPool.open(*TABLES)
    Boto::Database::Connections.register(WithoutIdShop, @pool)
    [WithoutIdShop::ProductRepository, WithoutIdShop::TagRepository, LINK].each { it.prepare!(@pool) }
    @product = WithoutIdShop::ProductRepository.create(name: "Dom")
    @other_product = WithoutIdShop::ProductRepository.create(name: "Emma")
    @tag = WithoutIdShop::TagRepository.create(label: "lit")
    @other_tag = WithoutIdShop::TagRepository.create(label: "ficcao")
  end

  def teardown
    Boto::Database::Connections.unregister(WithoutIdShop)
    @pool.disconnect
  end

  def test_create_inserts_the_link_and_returns_the_model_without_an_id
    link = LINK.create(product: @product, tag: @tag)

    assert_instance_of WithoutIdShop::ProductTag, link
    assert_equal [@product.id, @tag.id], [link.product_id, link.tag_id]
    refute_respond_to link, :id
    assert_equal 1, count_links
  end

  def test_where_all_exists_and_count_work_without_an_id
    seed_links

    assert_equal [[1, 1], [1, 2], [2, 1]], LINK.all.map { [it.product_id, it.tag_id] }
    assert_equal [[1, 1], [1, 2]], LINK.where(product_id: 1).map { [it.product_id, it.tag_id] }
    assert LINK.exists?(product_id: 2, tag_id: 1)
    refute LINK.exists?(product_id: 2, tag_id: 2)
    assert_equal 3, LINK.count
    assert_equal 2, LINK.count(product_id: 1)
  end

  def test_includes_loads_both_belongs_to
    seed_links

    link = LINK.where(product_id: 2, tag_id: 1, includes: %i[product tag]).first

    assert_equal "Emma", link.product.name
    assert_equal "lit", link.tag.label
  end

  def test_find_update_and_delete_by_id_are_refused
    seed_links
    message = "WithoutIdShop::ProductTagRepository has no id: use where(...) or delete_where(...)"

    [-> { LINK.find(1) }, -> { LINK.find!(1) }, -> { LINK.update(1, tag_id: 2) }, -> { LINK.delete(1) }].each do |call|
      error = assert_raises(Boto::Repository::MissingIdError) { call.call }

      assert_equal message, error.message
    end
    assert_equal 3, LINK.count
  end

  def test_delete_where_removes_the_matching_links_and_returns_how_many
    seed_links

    assert_equal 1, LINK.delete_where(product_id: 1, tag_id: 1)
    assert_equal 0, LINK.delete_where(product_id: 9)
    assert_equal 2, LINK.count
  end

  def test_delete_where_without_a_filter_is_refused
    seed_links

    error = assert_raises(ArgumentError) { LINK.delete_where }

    assert_equal "delete_where needs at least one filter", error.message
    assert_equal 3, LINK.count
  end

  def test_delete_where_checks_the_field_names
    error = assert_raises(ArgumentError) { LINK.delete_where(nope: 1) }

    assert_includes error.message, 'unknown field "nope"'
  end

  def test_delete_where_works_on_a_model_with_an_id
    assert_equal 1, WithoutIdShop::ProductRepository.delete_where(name: "Dom")
    assert_equal 1, WithoutIdShop::ProductRepository.count
  end

  def test_check_accepts_a_table_without_id
    assert_nil LINK.check!(@pool)
  end

  def test_check_refuses_a_table_with_id_when_the_model_declares_id_false
    db = MemoryPool.open(
      "CREATE TABLE products (id INTEGER PRIMARY KEY, name VARCHAR(255))",
      "CREATE TABLE tags (id INTEGER PRIMARY KEY, label VARCHAR(255))",
      "CREATE TABLE product_tags (id INTEGER PRIMARY KEY, product_id INTEGER NOT NULL REFERENCES products (id), " \
      "tag_id INTEGER NOT NULL REFERENCES tags (id))"
    )

    error = assert_raises(Boto::Repository::SchemaMismatch) { LINK.check!(db) }

    assert_equal "WithoutIdShop::ProductTagRepository: table product_tags has an id column, " \
                 "but WithoutIdShop::ProductTag declares id false", error.message
  ensure
    db&.disconnect
  end

  private

  def seed_links
    LINK.create(product: @other_product, tag: @tag)
    LINK.create(product: @product, tag: @other_tag)
    LINK.create(product: @product, tag: @tag)
  end

  def count_links = @pool.select("SELECT COUNT(*) FROM product_tags").first.first
end
