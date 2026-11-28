# frozen_string_literal: true

require "test_helper"
require "sequel"
require "fileutils"
require "tmpdir"

# Boto migrations and Sequel.migration files in one folder, applied in one timestamp order.
class MigratorBotoMigrationTest < Minitest::Test
  SEQUEL_FILE = "20261127120000_create_categories.rb"
  BOTO_FILE = "20261127120100_create_products.rb"
  BOTO_ALTER_FILE = "20261127120200_add_stock_to_products.rb"

  def setup
    @tmp = Dir.mktmpdir("boto-migrator-mixed")
    @dir = File.join(@tmp, "db", "migrations")
    FileUtils.mkdir_p(@dir)
    @db = Sequel.sqlite(File.join(@tmp, "app.db"))
    write(SEQUEL_FILE, <<~RUBY)
      Sequel.migration do
        change { create_table(:categories) { primary_key :id } }
      end
    RUBY
    write(BOTO_FILE, <<~RUBY)
      Boto::Migration.define do
        create_table :products do |t|
          t.string :name, size: 80
          t.references :category
        end
      end
    RUBY
    write(BOTO_ALTER_FILE, <<~RUBY)
      Boto::Migration.define do
        alter_table :products do |t|
          t.add :stock, :integer, default: 0
        end
      end
    RUBY
  end

  def teardown
    @db.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def test_migrate_applies_both_kinds_in_order
    migrator = Boto::Database::Migrator.new(@db, @dir)

    assert_equal [SEQUEL_FILE, BOTO_FILE, BOTO_ALTER_FILE], migrator.migrate
    assert @db.table_exists?(:categories)
    assert_equal %i[id name category_id created_at updated_at stock],
                 @db.schema(:products, reload: true).map(&:first)
  end

  def test_status_lists_every_file_as_up_after_migrate
    migrator = Boto::Database::Migrator.new(@db, @dir)
    migrator.migrate

    assert_equal [[SEQUEL_FILE, :up], [BOTO_FILE, :up], [BOTO_ALTER_FILE, :up]], migrator.status
  end

  def test_rollback_undoes_the_newest_first
    migrator = Boto::Database::Migrator.new(@db, @dir)
    migrator.migrate

    assert_equal [BOTO_ALTER_FILE], migrator.rollback(steps: 1)
    refute column?(:stock)

    assert_equal [BOTO_FILE, SEQUEL_FILE], migrator.rollback(steps: 2)
    refute @db.table_exists?(:products)
    refute @db.table_exists?(:categories)
  end

  def test_project_ids_reach_the_boto_files
    migrator = Boto::Database::Migrator.new(@db, @dir, ids: :uuid_v4)
    migrator.migrate

    assert_equal "varchar(36)", @db.schema(:products, reload: true).to_h.fetch(:id)[:db_type]
  end

  def test_irreversible_rollback_leaves_the_version_applied
    write("20261127120300_drop_categories.rb", <<~RUBY)
      Boto::Migration.define do
        drop_table :categories
      end
    RUBY
    migrator = Boto::Database::Migrator.new(@db, @dir)
    migrator.migrate

    assert_raises(Boto::Migration::IrreversibleError) { migrator.rollback(steps: 1) }
    assert_equal :up, migrator.status.last.last
  end

  private

  def column?(column)
    @db.schema(:products, reload: true).to_h.key?(column)
  end

  def write(name, source)
    File.write(File.join(@dir, name), source)
  end
end
