# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

class PlanTest < Minitest::Test
  FIRST = "20261127120000_first.rb"
  SECOND = "20261127120100_second.rb"

  def setup
    @tmp = Dir.mktmpdir("boto-plan")
    @dir = File.join(@tmp, "db", "migrations")
    FileUtils.mkdir_p(@dir)
    @db = Sequel.sqlite
  end

  def teardown
    @db.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def test_collects_every_problem_of_every_pending_file_and_runs_no_sql
    write(FIRST, <<~RUBY)
      Boto::Migration.define do
        create_table :orders do |t|
          t.column :strin, :name
          t.string :Bad
        end
        drop_table :nope
      end
    RUBY
    write(SECOND, <<~RUBY)
      Boto::Migration.define do
        alter_table :prodcts do |t|
          t.add :stock, :integer, size: 4
        end
      end
    RUBY

    error = assert_raises(Boto::Migration::PlanError) { plan.check_migrate!([FIRST, SECOND]) }

    assert_equal [
      "#{FIRST}:3: unknown type :strin (did you mean :string?)",
      "#{FIRST}:4: :Bad is not a valid name, use lowercase letters, digits and _",
      "#{FIRST}:6: table :nope is not created by any migration and does not exist",
      "#{SECOND}:2: table :prodcts is not created by any migration and does not exist",
      "#{SECOND}:3: size is not an option of integer"
    ], error.problems
    assert_empty @db.tables
  end

  def test_table_created_by_an_earlier_pending_migration_is_accepted
    write(FIRST, <<~RUBY)
      Boto::Migration.define do
        create_table(:orders) { |t| t.string :name; t.string :colour }
      end
    RUBY
    write(SECOND, <<~RUBY)
      Boto::Migration.define do
        alter_table(:orders) do |t|
          t.add :stock, :integer
          t.rename :colour, :color
          t.drop :name
          t.index :stock
        end
      end
    RUBY

    assert_nil plan.check_migrate!([FIRST, SECOND])
  end

  def test_drop_rename_and_index_need_an_existing_column
    @db.create_table(:items) { String :sku }
    write(FIRST, <<~RUBY)
      Boto::Migration.define do
        alter_table(:items) do |t|
          t.drop :colour
          t.rename :colour, :color
          t.index :colour
        end
      end
    RUBY

    error = assert_raises(Boto::Migration::PlanError) { plan.check_migrate!([FIRST]) }

    assert_equal ["#{FIRST}:3: column :colour is not in table :items",
                  "#{FIRST}:4: column :colour is not in table :items",
                  "#{FIRST}:5: column :colour is not in table :items"], error.problems
  end

  def test_references_type_must_match_the_primary_key_of_the_target
    @db.create_table(:categories) { primary_key :id }
    write(FIRST, <<~RUBY)
      Boto::Migration.define do
        create_table(:products) { |t| t.references :category, type: :integer }
        create_table(:tags) { |t| t.references :category, type: :uuid }
      end
    RUBY

    error = assert_raises(Boto::Migration::PlanError) { plan.check_migrate!([FIRST]) }

    assert_equal ["#{FIRST}:3: categories primary key is not uuid"], error.problems
  end

  def test_sequel_migration_before_a_boto_file_is_not_validated
    write("20261127120000_legacy.rb", <<~RUBY)
      Sequel.migration do
        change { create_table(:legacy) { primary_key :id } }
      end
    RUBY
    write(SECOND, <<~RUBY)
      Boto::Migration.define do
        alter_table(:legacy) { |t| t.add :stock, :integer }
      end
    RUBY

    assert_nil plan.check_migrate!(["20261127120000_legacy.rb", SECOND])
  end

  def test_rollback_refuses_an_irreversible_migration
    write(FIRST, <<~RUBY)
      Boto::Migration.define do
        execute "DELETE FROM orders"
      end
    RUBY

    error = assert_raises(Boto::Migration::IrreversibleError) { plan.check_rollback!([FIRST]) }

    assert_equal "#{FIRST}:2: rollback needs a down { } block (irreversible: execute)", error.message
  end

  def test_rollback_refuses_up_without_down_and_accepts_an_explicit_down
    write(FIRST, "Boto::Migration.define do\n  up { execute 'SELECT 1' }\nend\n")
    write(SECOND, <<~RUBY)
      Boto::Migration.define do
        up { execute "SELECT 1" }
        down { execute "SELECT 2" }
      end
    RUBY

    error = assert_raises(Boto::Migration::IrreversibleError) { plan.check_rollback!([FIRST, SECOND]) }

    assert_equal "#{FIRST}:2: rollback needs a down { } block (irreversible: up { })", error.message
  end

  def test_up_and_operations_together_are_a_problem
    write(FIRST, <<~RUBY)
      Boto::Migration.define do
        create_table(:orders) { |t| t.string :name }
        up { execute "SELECT 1" }
      end
    RUBY

    error = assert_raises(Boto::Migration::PlanError) { plan.check_migrate!([FIRST]) }

    assert_equal ["#{FIRST}:3: up { } replaces the operations of the file; use one or the other"], error.problems
  end

  def test_composite_key_must_name_columns_declared_in_the_table
    @db.create_table(:products) { primary_key :id }
    write(FIRST, <<~RUBY)
      Boto::Migration.define do
        create_table :product_tags, id: false, timestamps: false do |t|
          t.references :product
          t.primary_key [:product_id, :tag_id]
        end
      end
    RUBY

    error = assert_raises(Boto::Migration::PlanError) { plan.check_migrate!([FIRST]) }

    assert_equal ["#{FIRST}:4: column :tag_id is not in table :product_tags"], error.problems
  end

  def test_references_to_a_table_without_id_are_refused
    write(SECOND, <<~RUBY)
      Boto::Migration.define do
        create_table :labels, id: false, timestamps: false do |t|
          t.string :name
        end
        create_table :items do |t|
          t.references :label
        end
      end
    RUBY

    error = assert_raises(Boto::Migration::PlanError) { plan.check_migrate!([SECOND]) }

    assert_equal ["#{SECOND}:6: table :labels has no id to reference"], error.problems
  end

  def test_primary_key_is_refused_for_a_table_with_id_and_runs_no_sql
    write(FIRST, <<~RUBY)
      Boto::Migration.define do
        create_table :codes do |t|
          t.string :code
          t.primary_key [:code]
        end
      end
    RUBY

    error = assert_raises(Boto::Migration::PlanError) { plan.check_migrate!([FIRST]) }

    assert_equal ["#{FIRST}:4: primary_key needs id: false, a table with id uses id as its primary key"], error.problems
    refute @db.table_exists?(:codes)
  end

  private

  def plan = Boto::Migration::Plan.new(@db, @dir, ids: :integer)

  def write(name, source)
    File.write(File.join(@dir, name), source)
  end
end
