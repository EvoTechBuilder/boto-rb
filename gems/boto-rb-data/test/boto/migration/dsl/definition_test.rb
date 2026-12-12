# frozen_string_literal: true

require "test_helper"
require "boto/migration/dsl/apply_helper"

class DefinitionMigrationTest < Minitest::Test
  include ApplyHelper

  def setup
    @pool = MemoryPool.open
  end

  def teardown
    @pool.disconnect
  end

  def test_up_and_down_blocks_run_raw_sql
    definition = lambda do
      up { execute "CREATE TABLE raw_one (id integer)" }
      down { execute "DROP TABLE raw_one" }
    end

    apply_migration(@pool, &definition)
    assert SchemaProbe.table?(@pool, :raw_one)

    apply_migration(@pool, direction: :down, &definition)
    refute SchemaProbe.table?(@pool, :raw_one)
  end

  def test_rollback_of_create_table_drops_the_table
    definition = -> { create_table(:items) { |t| t.string :name } }
    apply_migration(@pool, &definition)

    apply_migration(@pool, direction: :down, &definition)

    refute SchemaProbe.table?(@pool, :items)
  end

  def test_execute_without_down_is_irreversible
    error = assert_raises(Boto::Migration::IrreversibleError) do
      apply_migration(@pool, direction: :down) { execute "SELECT 1" }
    end

    assert_includes error.message, "irreversible: execute"
  end

  def test_drop_table_without_down_is_irreversible
    apply_migration(@pool) { create_table(:items) { |t| t.string :name } }

    assert_raises(Boto::Migration::IrreversibleError) do
      apply_migration(@pool, direction: :down) { drop_table :items }
    end
    assert SchemaProbe.table?(@pool, :items)
  end

  def test_up_block_without_down_block_is_irreversible
    error = assert_raises(Boto::Migration::IrreversibleError) do
      apply_migration(@pool, direction: :down) { up { execute "SELECT 1" } }
    end

    assert_includes error.message, "irreversible: up { }"
  end

  def test_up_block_and_operations_together_are_refused
    error = assert_raises(ArgumentError) do
      apply_migration(@pool) do
        create_table(:items) { |t| t.string :name }
        up { execute "SELECT 1" }
      end
    end

    assert_includes error.message, "use one or the other"
    refute SchemaProbe.table?(@pool, :items)
  end

  def test_explicit_down_wins_over_the_automatic_one
    definition = lambda do
      create_table(:items) { |t| t.string :name }
      down { execute "DROP TABLE items" }
    end
    apply_migration(@pool, &definition)

    apply_migration(@pool, direction: :down, &definition)

    refute SchemaProbe.table?(@pool, :items)
  end

  def test_bound_definition_keeps_location_and_block
    definition = Boto::Migration::Dsl::Definition.new(block: proc {}, location: "a.rb:3")

    bound = definition.bind(:uuid_v7)

    assert_equal [:uuid_v7, "a.rb:3"], [bound.ids, bound.location]
  end
end
