# frozen_string_literal: true

require "test_helper"
require "boto/migration/dsl/apply_helper"

class AlterTableMigrationTest < Minitest::Test
  include ApplyHelper

  def setup
    @pool = MemoryPool.open
    apply_migration(@pool) do
      create_table(:items) do |t|
        t.string :name
        t.string :sku
      end
    end
  end

  def teardown
    @pool.disconnect
  end

  def test_add_creates_the_column_with_its_type_and_options
    apply_migration(@pool) { alter_table(:items) { |t| t.add :stock, :integer, default: 0, null: false } }

    info = SchemaProbe.column_info(@pool, :items, :stock)
    assert_equal :integer, info[:type]
    refute info[:null]
  end

  def test_add_refuses_a_size_on_integer_before_any_sql
    error = assert_raises(ArgumentError) do
      apply_migration(@pool) { alter_table(:items) { |t| t.add :stock, :integer, size: 4 } }
    end

    assert_equal "migration.rb:1: size is not an option of integer", error.message
    refute column?(:stock)
  end

  def test_index_creates_a_named_index
    apply_migration(@pool) { alter_table(:items) { |t| t.index :sku, unique: true } }

    assert SchemaProbe.index(@pool, :items, :items_sku_index).unique
  end

  def test_rename_changes_the_column_name
    apply_migration(@pool) { alter_table(:items) { |t| t.rename :name, :title } }

    refute column?(:name)
    assert column?(:title)
  end

  def test_native_adds_the_raw_type
    apply_migration(@pool) { alter_table(:items) { |t| t.native :search, "varchar(10)" } }

    assert_equal "varchar(10)", SchemaProbe.column_info(@pool, :items, :search)[:db_type]
  end

  def test_references_adds_the_column_with_its_foreign_key
    apply_migration(@pool) { create_table(:categories) { |t| t.string :label } }

    apply_migration(@pool) { alter_table(:items) { |t| t.references :category, on_delete: :set_null } }

    assert column?(:category_id)
    assert_equal [:categories, :set_null], SchemaProbe.foreign_key(@pool, :items).values_at(:table, :on_delete)
  end

  def test_rollback_of_add_drops_the_column
    definition = -> { alter_table(:items) { |t| t.add :stock, :integer } }
    apply_migration(@pool, &definition)

    apply_migration(@pool, direction: :down, &definition)

    refute column?(:stock)
  end

  def test_rollback_of_index_drops_the_index
    definition = -> { alter_table(:items) { |t| t.index :sku } }
    apply_migration(@pool, &definition)

    apply_migration(@pool, direction: :down, &definition)

    assert_nil SchemaProbe.index(@pool, :items, :items_sku_index)
  end

  def test_drop_without_down_is_irreversible_and_undoes_nothing
    error = assert_raises(Boto::Migration::IrreversibleError) do
      apply_migration(@pool, direction: :down) { alter_table(:items) { |t| t.drop :name } }
    end

    assert_equal "migration.rb:1: rollback needs a down { } block (irreversible: drop items.name)", error.message
    assert column?(:name)
  end

  def test_rename_is_irreversible
    assert_raises(Boto::Migration::IrreversibleError) do
      apply_migration(@pool, direction: :down) { alter_table(:items) { |t| t.rename :name, :title } }
    end
  end

  def test_mixed_reversible_steps_roll_back_in_reverse_order
    definition = lambda do
      alter_table(:items) do |t|
        t.add :stock, :integer
        t.index :stock
      end
    end
    apply_migration(@pool, &definition)

    apply_migration(@pool, direction: :down, &definition)

    refute column?(:stock)
  end

  private

  def column?(column) = SchemaProbe.column?(@pool, :items, column)
end
