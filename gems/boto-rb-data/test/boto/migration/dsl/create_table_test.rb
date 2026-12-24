# frozen_string_literal: true

require "test_helper"
require "boto/migration/dsl/apply_helper"

class CreateTableMigrationTest < Minitest::Test
  include ApplyHelper

  def setup
    @pool = MemoryPool.open
  end

  def teardown
    @pool.disconnect
  end

  def test_each_type_becomes_its_column_on_sqlite
    apply_migration(@pool) do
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
    schema = SchemaProbe.columns(@pool, :samples)

    assert_equal %i[string string integer integer float decimal boolean date datetime string string],
                 %i[a b c d e f g h i j k].map { schema.fetch(it)[:type] }
    assert_equal "varchar(40)", schema[:a][:db_type]
    refute schema[:a][:null]
  end

  def test_integer_primary_key_by_default
    apply_migration(@pool) { create_table(:items) { |t| t.string :name } }

    assert_equal [:integer, true], column_info(:items, :id).values_at(:type, :primary_key)
  end

  def test_uuid_primary_key_from_the_project_ids
    apply_migration(@pool, ids: :uuid_v7) { create_table(:items) { |t| t.string :name } }

    assert_equal ["varchar(36)", true], column_info(:items, :id).values_at(:db_type, :primary_key)
  end

  def test_id_option_overrides_the_project_ids
    apply_migration(@pool, ids: :integer) { create_table(:items, id: :uuid) { |t| t.string :name } }

    assert_equal "varchar(36)", column_info(:items, :id)[:db_type]
  end

  def test_bigint_id_is_an_auto_incremented_integer_on_sqlite
    apply_migration(@pool) { create_table(:items, id: :bigint, timestamps: false) { |t| t.string :name } }
    @pool.execute("INSERT INTO items (name) VALUES ('a')")

    assert_equal [1], @pool.select("SELECT id FROM items").map { it.first.to_i }
    assert column_info(:items, :id)[:primary_key]
  end

  def test_timestamps_are_on_by_default_and_not_null
    apply_migration(@pool) { create_table(:items) { |t| t.string :name } }

    assert_equal [false, false], %i[created_at updated_at].map { column_info(:items, it)[:null] }
  end

  def test_timestamps_can_be_turned_off
    apply_migration(@pool) { create_table(:items, timestamps: false) { |t| t.string :name } }

    refute column?(:items, :created_at)
    refute column?(:items, :updated_at)
  end

  def test_references_to_an_integer_key
    create_categories(ids: :integer)

    apply_migration(@pool) { create_table(:products) { |t| t.references :category, on_delete: :cascade } }

    assert_equal :integer, column_info(:products, :category_id)[:type]
    assert_equal %i[categories cascade], foreign_key(:products).values_at(:table, :on_delete)
  end

  def test_references_to_a_uuid_key_copies_its_type
    create_categories(ids: :uuid_v7)

    apply_migration(@pool) { create_table(:products) { |t| t.references :category } }

    assert_equal "varchar(36)", column_info(:products, :category_id)[:db_type]
    refute column_info(:products, :category_id)[:null]
  end

  def test_references_plural_of_a_word_ending_in_y
    create_categories(ids: :integer, name: :companies)

    apply_migration(@pool) { create_table(:products) { |t| t.references :company } }

    assert_equal :companies, foreign_key(:products)[:table]
  end

  def test_references_rejects_an_unknown_on_delete
    error = assert_raises(ArgumentError) do
      apply_migration(@pool) { create_table(:products) { |t| t.references :category, on_delete: :nullify } }
    end

    assert_equal "migration.rb:1: on_delete must be one of restrict, cascade, set_null", error.message
  end

  def test_index_is_named_by_table_and_columns
    apply_migration(@pool) do
      create_table(:items) do |t|
        t.string :sku
        t.index %i[sku], unique: true
      end
    end

    assert SchemaProbe.index(@pool, :items, :items_sku_index).unique
  end

  def test_invalid_names_are_refused_before_any_sql
    error = assert_raises(ArgumentError) { apply_migration(@pool) { create_table("Items") { |t| t.string :a } } }

    assert_includes error.message, "is not a valid name"
    refute table?(:Items)
  end

  def test_invalid_column_option_is_refused_with_the_location
    error = assert_raises(ArgumentError) do
      apply_migration(@pool) { create_table(:items) { |t| t.decimal :price } }
    end

    assert_equal "migration.rb:1: decimal requires precision:; decimal requires scale:", error.message
    refute table?(:items)
  end

  def test_postgres_sql_uses_the_catalog_types
    sql = mock_sql(Boto::Orm::Dialects::Postgres::INSTANCE, ids: :uuid_v7) do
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
    assert_includes sql, "\"id\" uuid NOT NULL PRIMARY KEY"
  end

  def test_id_false_creates_no_id_column
    apply_migration(@pool) { create_table(:product_tags, id: false, timestamps: false) { |t| t.string :label } }

    refute column?(:product_tags, :id)
    assert column?(:product_tags, :label)
  end

  def test_composite_primary_key_on_a_table_without_id
    @pool.ddl.create_table(:products) { primary_key :id }
    @pool.ddl.create_table(:tags) { primary_key :id }
    apply_migration(@pool) do
      create_table(:product_tags, id: false, timestamps: false) do |t|
        t.references :product
        t.references :tag
        t.primary_key %i[product_id tag_id]
      end
    end

    primary = SchemaProbe.columns(@pool, :product_tags).filter_map { |name, info| name if info[:primary_key] }
    assert_equal %i[product_id tag_id], primary
  end

  def test_primary_key_is_refused_for_a_table_with_id
    error = assert_raises(ArgumentError) do
      apply_migration(@pool) do
        create_table(:codes) do |t|
          t.string :code
          t.primary_key %i[code]
        end
      end
    end

    assert_equal "migration.rb:1: primary_key needs id: false, a table with id uses id as its primary key",
                 error.message
    refute table?(:codes)
  end

  def test_primary_key_needs_its_columns_declared_before_it
    error = assert_raises(ArgumentError) do
      apply_migration(@pool) { create_table(:product_tags, id: false) { |t| t.primary_key %i[a_id] } }
    end

    assert_equal "migration.rb:1: primary_key uses columns not declared before it: a_id", error.message
  end

  def test_references_to_a_table_without_id_are_refused
    @pool.ddl.create_table(:labels) { column :name, "varchar(255)" }

    error = assert_raises(ArgumentError) do
      apply_migration(@pool) { create_table(:items) { |t| t.references :label } }
    end

    assert_equal "migration.rb:1: table :labels has no id to reference", error.message
    refute table?(:items)
  end

  private

  def create_categories(ids:, name: :categories)
    apply_migration(@pool, ids: ids) { create_table(name) { |t| t.string :name } }
  end

  def mock_sql(dialect, ids: :integer, &)
    capture = SqlCapture.new(dialect)
    apply_migration(capture, ids: ids, &)
    capture.sqls.join("\n")
  end

  def table?(table) = SchemaProbe.table?(@pool, table)
  def column?(table, column) = SchemaProbe.column?(@pool, table, column)
  def column_info(table, column) = SchemaProbe.column_info(@pool, table, column)
  def foreign_key(table) = SchemaProbe.foreign_key(@pool, table)
end
