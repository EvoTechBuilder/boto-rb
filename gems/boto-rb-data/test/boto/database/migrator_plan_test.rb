# frozen_string_literal: true

require "test_helper"
require "sequel"
require "fileutils"
require "tmpdir"

# The plan runs before migrate and rollback: a problem anywhere stops the whole run before any SQL.
class MigratorPlanTest < Minitest::Test
  ORDERS = "20261127120000_create_orders.rb"
  BROKEN = "20261127120100_broken.rb"
  EXECUTE = "20261127120200_execute.rb"
  LEGACY = "20261127120300_legacy.rb"

  def setup
    @tmp = Dir.mktmpdir("boto-migrator-plan")
    @dir = File.join(@tmp, "db", "migrations")
    FileUtils.mkdir_p(@dir)
    @db = Sequel.sqlite(File.join(@tmp, "app.db"))
  end

  def teardown
    @db.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def test_a_problem_in_a_later_file_stops_the_whole_migrate
    write(ORDERS, "Boto::Migration.define { create_table(:orders) { |t| t.string :name } }")
    write(BROKEN, "Boto::Migration.define { create_table(:broken) { |t| t.column :strin, :name } }")

    error = assert_raises(Boto::Migration::PlanError) { migrator.migrate }

    assert_equal ["#{BROKEN}:1: unknown type :strin (did you mean :string?)"], error.problems
    assert_empty @db.tables
    assert_equal [[ORDERS, :down], [BROKEN, :down]], migrator.status
  end

  def test_irreversible_rollback_is_refused_before_any_sql
    write(ORDERS, "Boto::Migration.define { create_table(:orders) { |t| t.string :name } }")
    write(EXECUTE, "Boto::Migration.define { execute 'SELECT 1' }")
    migrator.migrate

    assert_raises(Boto::Migration::IrreversibleError) { migrator.rollback(steps: 1) }

    assert @db.table_exists?(:orders)
    assert_equal [[ORDERS, :up], [EXECUTE, :up]], migrator.status
  end

  def test_sequel_migration_runs_without_validation
    write(ORDERS, <<~RUBY)
      Sequel.migration do
        change { create_table(:orders) { primary_key :id } }
      end
    RUBY
    write(LEGACY, "Boto::Migration.define { alter_table(:orders) { |t| t.add :stock, :integer } }")

    assert_equal [ORDERS, LEGACY], migrator.migrate
    assert_includes @db.schema(:orders, reload: true).to_h.keys, :stock
  end

  private

  def migrator = Boto::Database::Migrator.new(@db, @dir)

  def write(name, source)
    File.write(File.join(@dir, name), source)
  end
end
