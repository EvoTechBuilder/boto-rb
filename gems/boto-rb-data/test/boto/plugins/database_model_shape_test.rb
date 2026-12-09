# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "sequel"
require "tmpdir"

# Each scenario has its own namespace: a compiled model keeps its shape, so the scenarios cannot share models.
module ShapeLinkShop
  class Product < Boto::Model
    field :name, String
  end

  class Tag < Boto::Model
    field :label, String
  end

  class ProductTag < Boto::Model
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

module ShapeNoteShop
  class Note < Boto::Model
    field :body, String
  end

  class NoteRepository < Boto::Repository
    entity Note
    table :notes
  end
end

module ShapeDraftShop
  class Draft < Boto::Model
    field :title, String
  end

  class DraftRepository < Boto::Repository
    entity Draft
    table :drafts
  end
end

module ShapeLabelShop
  class Label < Boto::Model
    id false
    field :text, String
  end

  class LabelRepository < Boto::Repository
    entity Label
    table :labels
  end
end

class DatabaseModelShapeTest < Minitest::Test
  LINK_TABLES = [
    "CREATE TABLE products (id INTEGER PRIMARY KEY, name TEXT NOT NULL)",
    "CREATE TABLE tags (id INTEGER PRIMARY KEY, label TEXT NOT NULL)",
    "CREATE TABLE product_tags (product_id INTEGER NOT NULL, tag_id INTEGER NOT NULL)"
  ].freeze

  def setup
    @plugins = []
    @dir = Dir.mktmpdir("database-model-shape")
  end

  def teardown
    @plugins.each(&:stop)
    FileUtils.remove_entry(@dir)
  end

  def test_link_table_without_id_declared_in_the_model_has_no_id
    start_database(ShapeLinkShop, LINK_TABLES)

    refute_predicate ShapeLinkShop::ProductTag, :id?
    refute_predicate ShapeLinkShop::ProductTag, :timestamps?
    assert_predicate ShapeLinkShop::Product, :id?
  end

  def test_link_table_creates_and_filters_without_an_id
    start_database(ShapeLinkShop, LINK_TABLES)
    product = ShapeLinkShop::ProductRepository.create(name: "Dom")
    tag = ShapeLinkShop::TagRepository.create(label: "lit")

    link = ShapeLinkShop::ProductTagRepository.create(product:, tag:)

    assert_equal [product.id, tag.id], [link.product_id, link.tag_id]
    assert_equal 1, ShapeLinkShop::ProductTagRepository.where(product_id: product.id).size
  end

  def test_find_on_a_link_table_is_a_missing_id_error
    start_database(ShapeLinkShop, LINK_TABLES)

    assert_raises(Boto::Repository::MissingIdError) { ShapeLinkShop::ProductTagRepository.find(1) }
  end

  def test_finders_are_defined_once_the_shape_is_known
    start_database(ShapeLinkShop, LINK_TABLES)

    assert_respond_to ShapeLinkShop::ProductRepository, :find_by_name
  end

  def test_table_with_id_and_timestamps_keeps_both_for_a_model_without_declarations
    start_database(ShapeNoteShop, [
                     "CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT NOT NULL, " \
                     "created_at timestamp, updated_at timestamp)"
                   ])
    note = ShapeNoteShop::NoteRepository.create(body: "oi")

    assert_predicate ShapeNoteShop::Note, :id?
    assert_predicate ShapeNoteShop::Note, :timestamps?
    assert_equal note.id, ShapeNoteShop::NoteRepository.find!(note.id).id
  end

  def test_one_timestamp_column_fails_the_schema_check_on_the_missing_one
    error = assert_raises(Boto::Repository::SchemaMismatch) do
      start_database(ShapeDraftShop, [
                       "CREATE TABLE drafts (id INTEGER PRIMARY KEY, title TEXT NOT NULL, created_at timestamp)"
                     ])
    end

    assert_equal %(ShapeDraftShop::DraftRepository: column "updated_at" of ShapeDraftShop::Draft ) +
                 "is missing in table drafts", error.message
  end

  def test_declared_no_id_fails_when_the_table_has_an_id
    error = assert_raises(Boto::Repository::SchemaMismatch) do
      start_database(ShapeLabelShop, ["CREATE TABLE labels (id INTEGER PRIMARY KEY, text TEXT NOT NULL)"])
    end

    assert_match(/has an id column, but ShapeLabelShop::Label declares id false/, error.message)
  end

  private

  def write_database_yml(path)
    FileUtils.mkdir_p(File.join(@dir, "config"))
    File.write(File.join(@dir, "config", "database.yml"), "test:\n  url: \"sqlite://#{path}\"\n")
  end

  def start_database(namespace, statements)
    path = File.join(@dir, "#{namespace.name.downcase}.db")
    database = Sequel.sqlite(path)
    statements.each { database.run(_1) }
    database.disconnect
    write_database_yml(path)
    plugin = Boto::Plugins::Database.new(env_name: "test", env: {}, project_dir: @dir)
    plugin.attach(Struct.new(:title).new(namespace.name))
    @plugins << plugin
    plugin.start
  end
end
