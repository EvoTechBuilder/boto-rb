# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# The plan runs before migrate and rollback: a problem anywhere stops the whole run before any SQL.
class MigratorPlanTest < Minitest::Test
  ORDERS = "20261127120000_create_orders.rb"
  BROKEN = "20261127120100_broken.rb"
  EXECUTE = "20261127120200_execute.rb"
  ALTER = "20261127120300_alter_orders.rb"

  def setup
    @tmp = Dir.mktmpdir("boto-migrator-plan")
    @dir = File.join(@tmp, "db", "migrations")
    FileUtils.mkdir_p(@dir)
    @pool = FilePool.open(File.join(@tmp, "app.db"))
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def test_a_problem_in_a_later_file_stops_the_whole_migrate
    write(ORDERS, "Boto::Migration.define { create_table(:orders) { |t| t.string :name } }")
    write(BROKEN, "Boto::Migration.define { create_table(:broken) { |t| t.column :strin, :name } }")

    error = assert_raises(Boto::Migration::PlanError) { migrator.migrate }

    assert_equal ["#{BROKEN}:1: unknown type :strin (did you mean :string?)"], error.problems
    assert_empty @pool.schema.tables
    assert_equal [[ORDERS, :down], [BROKEN, :down]], migrator.status
  end

  def test_irreversible_rollback_is_refused_before_any_sql
    write(ORDERS, "Boto::Migration.define { create_table(:orders) { |t| t.string :name } }")
    write(EXECUTE, "Boto::Migration.define { execute 'SELECT 1' }")
    migrator.migrate

    assert_raises(Boto::Migration::IrreversibleError) { migrator.rollback(steps: 1) }

    assert table?(:orders)
    assert_equal [[ORDERS, :up], [EXECUTE, :up]], migrator.status
  end

  def test_a_file_that_does_not_define_a_migration_is_refused
    write(ORDERS, "1 + 1")

    error = assert_raises(ArgumentError) { migrator.migrate }

    assert_equal "#{ORDERS} must return Boto::Migration.define { }", error.message
    refute table?(:orders)
  end

  def test_alter_of_a_table_from_the_same_run_is_accepted
    write(ORDERS, "Boto::Migration.define { create_table(:orders) { |t| t.string :name } }")
    write(ALTER, "Boto::Migration.define { alter_table(:orders) { |t| t.add :stock, :integer } }")

    assert_equal [ORDERS, ALTER], migrator.migrate
    assert_includes @pool.schema.columns(:orders).map(&:name), :stock
  end

  private

  def migrator = Boto::Database::Migrator.new(@pool, @dir)

  def table?(table) = SchemaProbe.table?(@pool, table)

  def write(name, source)
    File.write(File.join(@dir, name), source)
  end
end
