# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# A database migrated by the Sequel migrator (before the Orm): its schema_migrations lists the two files, so the
# new migrator reads it as nothing pending and applies only what is new. The fixture is copied, never opened in place.
class MigratorFixtureTest < Minitest::Test
  FIXTURE_DB = File.expand_path("../../fixtures/sequel_migrated.sqlite3", __dir__)
  FIXTURE_MIGRATIONS = File.expand_path("../../fixtures/sequel_migrations", __dir__)
  CREATE_WIDGETS = "20260101000000_create_widgets.rb"
  ADD_SIZE = "20260102000000_add_size_to_widgets.rb"
  ADD_COLOR = "20260103000000_add_color_to_widgets.rb"

  def setup
    @tmp = Dir.mktmpdir("boto-fixture")
    @dir = File.join(@tmp, "migrations")
    FileUtils.cp_r(FIXTURE_MIGRATIONS, @dir)
    File.write(File.join(@dir, ADD_COLOR), <<~RUBY)
      Boto::Migration.define do
        alter_table(:widgets) { |t| t.add :color, :string }
      end
    RUBY
    @pool = FilePool.open(copy_of_fixture)
  end

  def teardown
    @pool.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def test_the_two_files_the_fixture_applied_are_not_pending
    assert_equal [[CREATE_WIDGETS, :up], [ADD_SIZE, :up], [ADD_COLOR, :down]], migrator.status
  end

  def test_migrate_applies_only_the_new_file
    assert_equal [ADD_COLOR], migrator.migrate

    assert SchemaProbe.column?(@pool, :widgets, :color)
    assert SchemaProbe.column?(@pool, :widgets, :size)
  end

  def test_rollback_undoes_the_new_file_and_keeps_the_fixture_rows
    migrator.migrate

    assert_equal [ADD_COLOR], migrator.rollback(steps: 1)
    assert_equal [CREATE_WIDGETS, ADD_SIZE],
                 @pool.select("SELECT filename FROM schema_migrations ORDER BY filename").flatten
  end

  private

  def migrator = Boto::Database::Migrator.new(@pool, @dir)

  def copy_of_fixture
    File.join(@tmp, "app.sqlite3").tap { FileUtils.cp(FIXTURE_DB, it) }
  end
end
