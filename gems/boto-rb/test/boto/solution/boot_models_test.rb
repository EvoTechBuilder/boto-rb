# frozen_string_literal: true

require "test_helper"
require "stringio"

class Boto::BootModelsTest < Minitest::Test
  FIXTURE = File.expand_path("../../fixtures/relations", __dir__)
  UUID = "0190f3a8-7c1d-7b2e-9f00-1a2b3c4d5e6f"

  def setup
    @boot = new_boot
  end

  def teardown
    @boot.shutdown
  end

  def new_boot
    Boto::Boot.new(Boto::Botofile.load(File.join(FIXTURE, "Botofile")), root: FIXTURE, env: {},
                                                                        warn_output: StringIO.new)
  end

  def test_boot_gives_the_models_the_id_type_of_the_project
    @boot.app("storefront")

    assert_equal Boto::Uuid, Storefront::Category.field_definitions.find { it.name == :id }.type
    assert_equal Boto::Uuid, Storefront::Product.field_definitions.find { it.name == :category_id }.type
  end

  def test_boot_resolves_the_relationships_of_the_models
    @boot.app("storefront")
    category = Storefront::Category.new(id: UUID, name: "Bebidas")
    product = Storefront::Product.new(name: "Café", category:)

    assert_equal UUID, product.category_id
    assert_same category, product.category
    assert_equal Storefront::Product, Storefront::Category.associations.find { it.name == :products }.target
  end

  def test_load_prepares_the_models_and_the_app_compiles_them_after_it_starts
    @boot.load("storefront")

    refute_predicate Storefront::Category, :compiled?

    @boot.app("storefront")

    assert_predicate Storefront::Category, :compiled?
  end

  def test_shutdown_unloads_the_models_and_the_next_boot_compiles_them_again
    @boot.app("storefront")
    first = Storefront::Category
    @boot.shutdown
    refute Storefront.const_defined?(:Category, false)

    @boot = new_boot
    @boot.app("storefront")

    refute_same first, Storefront::Category
    assert_equal Boto::Uuid, Storefront::Category.field_definitions.find { it.name == :id }.type
  end
end
