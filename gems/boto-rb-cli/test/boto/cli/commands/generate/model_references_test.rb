# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateModelReferencesTest < Minitest::Test
  include GenerateCommandHelpers

  ORDER_MODEL_PATH = "apps/sales/src/models/order.rb"
  ORDER_MIGRATION_PATH = "apps/sales/db/migrations/20261127130509_create_orders.rb"
  NOT_CREATED_NOTE = "note: products is not created by a migration of sales, so product_id has an index and no foreign key"

  def test_reference_to_a_local_model_is_a_belongs_to_without_a_model_option
    generate(%w[model catalogo category name:string{80}], clock: clock_at(CLOCK_TIME))
    generate(%w[model catalogo product category:references], clock: clock_at(CLOCK_TIME + 1))

    assert_includes read(MODEL_PATH), "  belongs_to :category\n"
    refute_includes read(MODEL_PATH), "model:"
  end

  def test_reference_to_a_model_in_a_ref_names_its_constant_and_indexes_the_column
    add_catalog_with_product

    generate(%w[model sales order product:references? quantity:integer], clock: clock_at(CLOCK_TIME))

    assert_includes read(ORDER_MODEL_PATH), %(  belongs_to :product, model: "Catalog::Product", required: false\n)
    assert_includes read(ORDER_MIGRATION_PATH), "    t.integer :product_id, null: true\n    t.index :product_id\n"
    refute_includes read(ORDER_MIGRATION_PATH), "t.references"
    assert_includes @out.string, "#{NOT_CREATED_NOTE}\n"
    refute_includes @out.string, "has_many"
  end

  def test_required_reference_to_a_model_in_a_ref_is_a_not_null_column
    add_catalog_with_product

    generate(%w[model sales order product:references], clock: clock_at(CLOCK_TIME))

    assert_includes read(ORDER_MIGRATION_PATH), "    t.integer :product_id, null: false\n"
  end

  def test_reference_found_in_two_refs_is_ambiguous
    add_two_libraries

    error = assert_raises(Boto::CLI::Error) { generate(%w[model sales order product:references]) }

    assert_equal "product is in catalog and stock; write catalog/product:references", error.message
    refute_path_exists File.join(@dir, ORDER_MODEL_PATH)
  end

  def test_explicit_reference_picks_the_project_named_in_it
    add_two_libraries

    generate(%w[model sales order catalog/product:references], clock: clock_at(CLOCK_TIME))

    assert_includes read(ORDER_MODEL_PATH), %(  belongs_to :product, model: "Catalog::Product"\n)
  end

  def test_explicit_reference_refuses_a_project_that_is_not_referenced
    add_catalog_with_product

    error = assert_raises(Boto::CLI::Error) { generate(%w[model sales order stock/product:references]) }

    assert_equal "stock is not referenced by sales (boto ref sales stock)", error.message
  end

  def test_explicit_reference_refuses_a_model_that_was_not_generated
    add_catalog_with_product

    error = assert_raises(Boto::CLI::Error) { generate(%w[model sales order catalog/category:references]) }

    assert_equal %(unknown model "catalog/category" for catalog/category:references (generate category first)),
                 error.message
  end

  def test_reference_keeps_the_foreign_key_when_a_local_migration_creates_the_table
    generate(%w[model catalogo category name:string{80}], clock: clock_at(CLOCK_TIME))
    generate(%w[model catalogo product category:references], clock: clock_at(CLOCK_TIME + 1))

    assert_includes read(PRODUCT_MIGRATION_NEXT_PATH), "    t.references :category\n"
    refute_includes @out.string, "is not created"
  end

  def test_reference_without_a_local_table_is_an_index_and_a_note
    generate(%w[model catalogo category name:string{80} --skip-migration], clock: clock_at(CLOCK_TIME))
    generate(%w[model catalogo product category:references?], clock: clock_at(CLOCK_TIME + 1))

    assert_includes read(PRODUCT_MIGRATION_NEXT_PATH),
                    "    t.integer :category_id, null: true\n    t.index :category_id\n"
    assert_includes @out.string,
                    "note: categories is not created by a migration of catalogo, so category_id has an index and no foreign key\n"
  end

  private

  # A library with a generated product, referenced by the webapi sales.
  def add_catalog_with_product
    add_library("catalog")
    Boto::CLI::Commands::Add.new(%w[webapi sales --refs catalog], cwd: @dir, out: @out, err: @err).call
    generate(%w[model catalog product name:string{120}])
    @out = StringIO.new
  end

  # Two libraries with a product each, both referenced by the webapi sales.
  def add_two_libraries
    add_library("catalog")
    add_library("stock")
    Boto::CLI::Commands::Add.new(%w[webapi sales --refs catalog,stock], cwd: @dir, out: @out, err: @err).call
    generate(%w[model catalog product name:string{120}])
    generate(%w[model stock product name:string{120}])
    @out = StringIO.new
  end
end
