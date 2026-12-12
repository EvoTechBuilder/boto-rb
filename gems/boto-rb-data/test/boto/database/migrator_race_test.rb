# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# Two migrators on one database. The second reads the list of applied files before the first finishes, as a
# process does when it starts while another one migrates; the check under the lock must then skip what is applied.
class MigratorRaceTest < Minitest::Test
  FIRST = "20261127120000_create_orders.rb"
  SECOND = "20261127120100_create_items.rb"

  # Reports nothing applied on its first read, as a migrator does when the list was read before another one ran.
  class StaleLedger < Boto::Migration::Ledger
    def initialize(pool)
      super
      @stale = true
    end

    def applied
      if @stale
        @stale = false
        return []
      end

      super
    end
  end

  def setup
    @tmp = Dir.mktmpdir("boto-migrator-race")
    @dir = File.join(@tmp, "db", "migrations")
    FileUtils.mkdir_p(@dir)
    @path = File.join(@tmp, "app.db")
    write(FIRST, "orders")
    write(SECOND, "items")
    @one = FilePool.open(@path)
    @two = FilePool.open(@path)
  end

  def teardown
    @one.disconnect
    @two.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def test_a_migrator_with_a_stale_list_skips_the_files_already_applied
    Boto::Database::Migrator.new(@one, @dir).migrate
    stale = Boto::Database::Migrator.new(@two, @dir, ledger: StaleLedger.new(@two))

    assert_equal [], stale.migrate
    assert_equal [[FIRST, :up], [SECOND, :up]], stale.status
  end

  def test_two_migrators_apply_each_file_once
    applied = Boto::Database::Migrator.new(@one, @dir).migrate + Boto::Database::Migrator.new(@two, @dir).migrate

    assert_equal [FIRST, SECOND], applied
    assert_equal 1, @two.select("SELECT COUNT(*) FROM schema_migrations WHERE filename = ?", [FIRST]).first.first
  end

  private

  def write(name, table)
    File.write(File.join(@dir, name), "Boto::Migration.define { create_table(:#{table}) { |t| t.string :name } }\n")
  end
end
