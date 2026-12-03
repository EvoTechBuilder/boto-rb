# frozen_string_literal: true

require "test_helper"
require "boto/migration/dsl/apply_helper"

class CreateTableMigrationTest < Minitest::Test
  include ApplyHelper

  def setup
    @db = Sequel.sqlite
  end

  def teardown
    @db.disconnect
  end

  def test_each_type_becomes_its_column_on_sqlite
    apply_migration(@db) do
      create_table :samples do |t|
        t.string :a, size: 40, null: false
        t.text :b
        t.integer :c
        t.bigint :d
        t.float :e
        t.decimal :f, precision: 8, scale: 3
        t.boolean :g
        t.date :h
        t.time :i
        t.json :j
        t.uuid :k
      end
    end
    schema = @db.schema(:samples).to_h

    assert_equal %i[string string integer integer float decimal boolean date datetime string string],
                 %i[a b c d e f g h i j k].map { schema.fetch(_1)[:type] }
    assert_equal "varchar(40)", schema[:a][:db_type]
    refute schema[:a][:allow_null]
  end

  def test_integer_primary_key_by_default
    apply_migration(@db) { create_table(:items) { |t| t.string :name } }

    assert_equal [:integer, true], column_info(:items, :id).values_at(:type, :primary_key)
  end

  def test_uuid_primary_key_from_the_project_ids
    apply_migration(@db, ids: :uuid_v7) { create_table(:items) { |t| t.string :name } }

    assert_equal ["varchar(36)", true], column_info(:items, :id).values_at(:db_type, :primary_key)
  end

  def test_id_option_overrides_the_project_ids
    apply_migration(@db, ids: :integer) { create_table(:items, id: :uuid) { |t| t.string :name } }

    assert_equal "varchar(36)", column_info(:items, :id)[:db_type]
  end

  def test_timestamps_are_on_by_default_and_not_null
    apply_migration(@db) { create_table(:items) { |t| t.string :name } }

    assert_equal [false, false], %i[created_at updated_at].map { column_info(:items, _1)[:allow_null] }
  end

  def test_timestamps_can_be_turned_off
    apply_migration(@db) { create_table(:items, timestamps: false) { |t| t.string :name } }

    refute column?(:items, :created_at)
    refute column?(:items, :updated_at)
  end

  def test_references_to_an_integer_key
    create_categories(ids: :integer)

    apply_migration(@db) { create_table(:products) { |t| t.references :category, on_delete: :cascade } }

    assert_equal :integer, column_info(:products, :category_id)[:type]
    assert_equal [:categories, :cascade], foreign_key(:products).values_at(:table, :on_delete)
  end

  def test_references_to_a_uuid_key_copies_its_type
    create_categories(ids: :uuid_v7)

    apply_migration(@db) { create_table(:products) { |t| t.references :category } }

    assert_equal "varchar(36)", column_info(:products, :category_id)[:db_type]
    refute column_info(:products, :category_id)[:allow_null]
  end

  def test_references_plural_of_a_word_ending_in_y
    create_categories(ids: :integer, name: :companies)

    apply_migration(@db) { create_table(:products) { |t| t.references :company } }

    assert_equal :companies, foreign_key(:products)[:table]
  end

  def test_references_rejects_an_unknown_on_delete
    error = assert_raises(ArgumentError) do
      apply_migration(@db) { create_table(:products) { |t| t.references :category, on_delete: :nullify } }
    end

    assert_equal "migration.rb:1: on_delete must be one of restrict, cascade, set_null", error.message
  end

  def test_index_is_named_by_table_and_columns
    apply_migration(@db) do
      create_table(:items) do |t|
        t.string :sku
        t.index %i[sku], unique: true
      end
    end

    index = @db.indexes(:items).fetch(:items_sku_index)
    assert index[:unique]
  end

  def test_invalid_names_are_refused_before_any_sql
    error = assert_raises(ArgumentError) { apply_migration(@db) { create_table("Items") { |t| t.string :a } } }

    assert_includes error.message, "is not a valid name"
    refute @db.table_exists?(:Items)
  end

  def test_invalid_column_option_is_refused_with_the_location
    error = assert_raises(ArgumentError) do
      apply_migration(@db) { create_table(:items) { |t| t.decimal :price } }
    end

    assert_equal "migration.rb:1: decimal requires precision:; decimal requires scale:", error.message
    refute @db.table_exists?(:items)
  end

  def test_postgres_sql_uses_the_catalog_types
    sql = mock_sql("postgres", ids: :uuid_v7) do
      create_table(:items) do |t|
        t.string :name, size: 120
        t.decimal :price, precision: 10, scale: 2
        t.json :meta
        t.boolean :active
      end
    end

    assert_includes sql, "\"name\" varchar(120)"
    assert_includes sql, "\"price\" numeric(10,2)"
    assert_includes sql, "\"meta\" jsonb"
    assert_includes sql, "\"active\" boolean"
    assert_includes sql, "\"id\" uuid PRIMARY KEY"
  end

  def test_mysql_sql_uses_the_catalog_types
    sql = mock_sql("mysql", ids: :uuid_v7) do
      create_table(:items) do |t|
        t.decimal :price, precision: 10, scale: 2
        t.json :meta
        t.boolean :active
        t.uuid :ref
      end
    end

    assert_includes sql, "decimal(10,2)"
    assert_includes sql, "json"
    assert_includes sql, "tinyint(1)"
    assert_includes sql, "char(36)"
  end

  def test_id_false_creates_no_id_column
    apply_migration(@db) { create_table(:product_tags, id: false, timestamps: false) { |t| t.string :label } }

    refute column?(:product_tags, :id)
    assert column?(:product_tags, :label)
  end

  def test_composite_primary_key_on_a_table_without_id
    @db.create_table(:products) { primary_key :id }
    @db.create_table(:tags) { primary_key :id }
    apply_migration(@db) do
      create_table(:product_tags, id: false, timestamps: false) do |t|
        t.references :product
        t.references :tag
        t.primary_key %i[product_id tag_id]
      end
    end

    primary = @db.schema(:product_tags).filter_map { |name, info| name if info[:primary_key] }
    assert_equal %i[product_id tag_id], primary
  end

  def test_primary_key_is_refused_for_a_table_with_id
    error = assert_raises(ArgumentError) do
      apply_migration(@db) { create_table(:codes) { |t| t.string :code; t.primary_key %i[code] } }
    end

    assert_equal "migration.rb:1: primary_key needs id: false, a table with id uses id as its primary key", error.message
    refute @db.table_exists?(:codes)
  end

  def test_primary_key_needs_its_columns_declared_before_it
    error = assert_raises(ArgumentError) do
      apply_migration(@db) { create_table(:product_tags, id: false) { |t| t.primary_key %i[a_id] } }
    end

    assert_equal "migration.rb:1: primary_key uses columns not declared before it: a_id", error.message
  end

  def test_references_to_a_table_without_id_are_refused
    @db.create_table(:labels) { String :name }

    error = assert_raises(ArgumentError) do
      apply_migration(@db) { create_table(:items) { |t| t.references :label } }
    end

    assert_equal "migration.rb:1: table :labels has no id to reference", error.message
    refute @db.table_exists?(:items)
  end

  private

  def create_categories(ids:, name: :categories)
    apply_migration(@db, ids: ids) { create_table(name) { |t| t.string :name } }
  end

  def mock_sql(host, ids: :integer, &block)
    db = Sequel.mock(host: host)
    apply_migration(db, ids: ids, &block)
    db.sqls.join("\n")
  end

  def column_info(table, column)
    @db.schema(table, reload: true).to_h.fetch(column)
  end

  def column?(table, column)
    @db.schema(table, reload: true).to_h.key?(column)
  end

  def foreign_key(table)
    @db.foreign_key_list(table).first
  end
end
