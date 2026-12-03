# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateMigrationTest < Minitest::Test
  include GenerateCommandHelpers

  def test_generated_migrations_apply_to_a_sqlite_database
    generate(%w[model catalogo category name:string{80}], clock: clock_at(CLOCK_TIME))
    generate(["model", PROJECT, "product", *ALL_TYPE_FIELDS], clock: clock_at(CLOCK_TIME + 1))
    db = Sequel.sqlite

    applied = Boto::Database::Migrator.new(db, File.join(@dir, "apps/catalogo/db/migrations")).migrate

    assert_equal %w[20261127130509_create_categories.rb 20261127130510_create_products.rb], applied
    assert_equal %i[category_id created_at description external_id id metadata name popularity price released_on
                    published_at stock updated_at weight active].sort,
                 db.schema(:products).map(&:first).sort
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
    refute File.exist?(File.join(@dir, "apps/catalogo/test/db"))
  end

  def test_migration_name_with_a_folder_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[migration catalogo products/create], clock: FixedClock.new(Time.now)) }

    assert_equal %(invalid migration name "products/create" (use lowercase snake_case, e.g. create_products)), error.message
  end
end
