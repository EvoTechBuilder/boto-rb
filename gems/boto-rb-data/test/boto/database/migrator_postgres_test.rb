# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# The migrator on PostgreSQL, where the lock is the advisory one. Runs only with BOTO_TEST_POSTGRES_URL set, on a
# database that is only for tests: the test drops the table it creates and the schema_migrations table.
class MigratorPostgresTest < Minitest::Test
  URL = ENV.fetch("BOTO_TEST_POSTGRES_URL", nil)
  WIDGETS = "20261127120000_create_pg_widgets.rb"
  COLOR = "20261127120100_add_color_to_pg_widgets.rb"

  def setup
    skip "set BOTO_TEST_POSTGRES_URL to run the PostgreSQL migrator test" unless URL

    @tmp = Dir.mktmpdir("boto-migrator-pg")
    @dir = File.join(@tmp, "db", "migrations")
    FileUtils.mkdir_p(@dir)
    write(WIDGETS, "Boto::Migration.define { create_table(:pg_widgets) { |t| t.string :name } }")
    write(COLOR, "Boto::Migration.define { alter_table(:pg_widgets) { |t| t.add :color, :string } }")
    @pool = Boto::Orm.connect(URL)
    drop_tables
  end

  def teardown
    return unless @pool

    drop_tables
    @pool.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def test_migrate_and_rollback_on_postgres
    assert_equal [WIDGETS, COLOR], migrator.migrate
    assert_equal [[WIDGETS, :up], [COLOR, :up]], migrator.status
    assert_equal [COLOR], migrator.rollback(steps: 1)
    refute SchemaProbe.column?(@pool, :pg_widgets, :color)
  end

  def test_migrate_again_applies_nothing_on_postgres
    migrator.migrate

    assert_equal [], migrator.migrate
  end

  private

  def migrator = Boto::Database::Migrator.new(@pool, @dir)

  def drop_tables
    @pool.execute("DROP TABLE IF EXISTS pg_widgets")
    @pool.execute("DROP TABLE IF EXISTS schema_migrations")
  end

  def write(name, source)
    File.write(File.join(@dir, name), source)
  end
end
