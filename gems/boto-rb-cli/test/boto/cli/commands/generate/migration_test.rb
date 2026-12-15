# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateMigrationTest < Minitest::Test
  include GenerateCommandHelpers

  def test_generated_migrations_apply_to_a_sqlite_database
    generate(%w[model catalogo category name:string{80}], clock: clock_at(CLOCK_TIME))
    generate(["model", PROJECT, "product", *ALL_TYPE_FIELDS], clock: clock_at(CLOCK_TIME + 1))
    db = Boto::Orm.connect("sqlite::memory:")

    applied = Boto::Database::Migrator.new(db, File.join(@dir, "apps/catalogo/db/migrations")).migrate

    assert_equal %w[20261127130509_create_categories.rb 20261127130510_create_products.rb], applied
    assert_equal %i[category_id created_at description external_id id metadata name popularity price released_on
                    published_at stock updated_at weight active].sort,
                 db.schema.columns(:products).map(&:name).sort
  ensure
    db&.disconnect
  end

  def test_migration_is_timestamped_with_the_clock_and_has_no_test
    generate(%w[migration catalogo create_products], clock: FixedClock.new(Time.utc(2026, 11, 27, 13, 5, 9)))

    assert_equal "create #{PRODUCT_MIGRATION_PATH}\n", @out.string
    assert_equal <<~RUBY, read(PRODUCT_MIGRATION_PATH)
      # frozen_string_literal: true

      Boto::Migration.define do
        # create_table :products do |t|
        #   t.string :name, null: false, size: 120
        # end
      end
    RUBY
    refute_path_exists File.join(@dir, "apps/catalogo/test/db")
  end

  def test_migrations_generated_in_the_same_second_keep_their_order
    clock = FixedClock.new(Time.utc(2026, 11, 27, 13, 5, 9))
    generate(%w[migration catalogo create_products], clock:)
    generate(%w[migration catalogo create_orders], clock:)

    assert_equal %w[20261127130509_create_products.rb 20261127130510_create_orders.rb],
                 Dir.children(File.join(@dir, "apps/catalogo/db/migrations")).sort
  end

  def test_local_time_field_is_a_time_column
    generate(["migration", PROJECT, "create_products", "starts_at:local_time"],
             clock: FixedClock.new(Time.utc(2026, 11, 27, 13, 5, 9)))

    assert_includes read(PRODUCT_MIGRATION_PATH), "    t.time :starts_at, null: false\n"
  end

  def test_migration_with_fields_creates_the_table_with_its_columns
    generate(["migration", PROJECT, "create_products", "name:string{120}", "price:decimal{10,2}"],
             clock: FixedClock.new(Time.utc(2026, 11, 27, 13, 5, 9)))

    assert_equal <<~RUBY, read(PRODUCT_MIGRATION_PATH)
      # frozen_string_literal: true

      Boto::Migration.define do
        create_table :products do |t|
          t.string :name, null: false, size: 120
          t.decimal :price, null: false, precision: 10, scale: 2
        end
      end
    RUBY
  end

  def test_migration_table_option_names_the_table
    generate(["migration", PROJECT, "add_stock", "--table", "stocks", "stock:integer"],
             clock: FixedClock.new(Time.utc(2026, 11, 27, 13, 5, 9)))

    assert_includes read("apps/catalogo/db/migrations/20261127130509_add_stock.rb"), "  create_table :stocks do |t|\n"
  end

  def test_migration_with_fields_needs_a_create_name_or_table
    error = assert_raises(Boto::CLI::Error) do
      generate(["migration", PROJECT, "products", "name:string{120}"], clock: FixedClock.new(Time.now))
    end

    assert_equal "migration with fields needs a create_<table> name or --table", error.message
  end

  def test_migration_table_option_is_checked
    error = assert_raises(Boto::CLI::Error) do
      generate(["migration", PROJECT, "products", "--table", "Products", "name:string"],
               clock: FixedClock.new(Time.now))
    end

    assert_equal %(invalid table "Products" (use lowercase snake_case)), error.message
  end

  def test_migration_field_must_be_scalar
    error = assert_raises(Boto::CLI::Error) do
      generate(["migration", PROJECT, "create_products", "tags:[string]"], clock: FixedClock.new(Time.now))
    end

    assert_equal %(migration field "tags" must be a scalar type or references), error.message
  end

  def test_migration_reference_without_local_model_is_a_plain_indexed_column
    generate(["migration", PROJECT, "create_orders", "product:references?", "buyer:references"],
             clock: FixedClock.new(Time.utc(2026, 11, 27, 13, 5, 9)))

    assert_equal <<~RUBY, read("apps/catalogo/db/migrations/20261127130509_create_orders.rb")
      # frozen_string_literal: true

      Boto::Migration.define do
        create_table :orders do |t|
          t.integer :product_id, null: true
          t.index :product_id
          t.integer :buyer_id, null: false
          t.index :buyer_id
        end
      end
    RUBY
    assert_includes @out.string, "note: products is not created by a migration of catalogo, so product_id has an index " \
                                 "and no foreign key\n"
  end

  def test_migration_reference_to_a_local_model_keeps_the_foreign_key
    generate(%w[model catalogo category name:string --skip-repository], clock: clock_at(CLOCK_TIME - 1))
    generate(["migration", PROJECT, "create_products", "category:references?"], clock: clock_at(CLOCK_TIME))

    assert_includes read(PRODUCT_MIGRATION_PATH), "    t.references :category, null: true\n"
  end

  def test_migration_name_with_a_folder_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[migration catalogo products/create], clock: FixedClock.new(Time.now)) }

    assert_equal %(invalid migration name "products/create" (use lowercase snake_case, e.g. create_products)),
                 error.message
  end
end
