# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"

# Boto migrations that depend on each other, applied in one timestamp order.
class MigratorBotoMigrationTest < Minitest::Test
  CATEGORIES_FILE = "20261127120000_create_categories.rb"
  BOTO_FILE = "20261127120100_create_products.rb"
  BOTO_ALTER_FILE = "20261127120200_add_stock_to_products.rb"

  def setup
    @tmp = Dir.mktmpdir("boto-migrator-mixed")
    @dir = File.join(@tmp, "db", "migrations")
    FileUtils.mkdir_p(@dir)
    @pool = FilePool.open(File.join(@tmp, "app.db"))
    write(CATEGORIES_FILE, <<~RUBY)
      Boto::Migration.define do
        create_table(:categories) { |t| t.string :name }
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
    @pool.disconnect
    FileUtils.remove_entry(@tmp)
  end

  def test_migrate_applies_every_file_in_order
    migrator = Boto::Database::Migrator.new(@pool, @dir)

    assert_equal [CATEGORIES_FILE, BOTO_FILE, BOTO_ALTER_FILE], migrator.migrate
    assert SchemaProbe.table?(@pool, :categories)
    assert_equal %i[id name category_id created_at updated_at stock],
                 @pool.schema.columns(:products).map(&:name)
  end

  def test_status_lists_every_file_as_up_after_migrate
    migrator = Boto::Database::Migrator.new(@pool, @dir)
    migrator.migrate

    assert_equal [[CATEGORIES_FILE, :up], [BOTO_FILE, :up], [BOTO_ALTER_FILE, :up]], migrator.status
  end

  def test_rollback_undoes_the_newest_first
    migrator = Boto::Database::Migrator.new(@pool, @dir)
    migrator.migrate

    assert_equal [BOTO_ALTER_FILE], migrator.rollback(steps: 1)
    refute column?(:stock)

    assert_equal [BOTO_FILE, CATEGORIES_FILE], migrator.rollback(steps: 2)
    refute SchemaProbe.table?(@pool, :products)
    refute SchemaProbe.table?(@pool, :categories)
  end

  def test_project_ids_reach_the_boto_files
    migrator = Boto::Database::Migrator.new(@pool, @dir, ids: :uuid_v4)
    migrator.migrate

    assert_equal "varchar(36)", SchemaProbe.column_info(@pool, :products, :id)[:db_type]
  end

  def test_irreversible_rollback_leaves_the_version_applied
    write("20261127120300_drop_categories.rb", <<~RUBY)
      Boto::Migration.define do
        drop_table :categories
      end
    RUBY
    migrator = Boto::Database::Migrator.new(@pool, @dir)
    migrator.migrate

    assert_raises(Boto::Migration::IrreversibleError) { migrator.rollback(steps: 1) }
    assert_equal :up, migrator.status.last.last
  end

  private

  def column?(column)
    SchemaProbe.column?(@pool, :products, column)
  end

  def write(name, source)
    File.write(File.join(@dir, name), source)
  end
end
