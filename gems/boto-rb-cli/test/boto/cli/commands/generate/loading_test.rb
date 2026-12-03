# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateLoadingTest < Minitest::Test
  include GenerateCommandHelpers

  def test_generated_model_test_passes_against_the_generated_model
    generate(%w[model catalogo category name:string{80} --skip-repository --skip-migration])
    generate(["model", PROJECT, "product", *ALL_TYPE_FIELDS, "--skip-repository", "--skip-migration"])
    boot = boot_project

    results = run_generated_test(MODEL_TEST_PATH)

    assert_operator results.size, :>=, 5
    assert_empty results.reject(&:passed?).map { [_1.name, _1.failures.map(&:message)] }
  ensure
    boot&.shutdown
  end

  def test_generated_endpoint_and_operation_load_with_the_project
    generate(%w[schema catalogo product id:integer --skip-tests])
    generate(%w[operation catalogo create_product --skip-tests])
    generate(%w[endpoint catalogo products/show get /products/:id id:integer --returns product --skip-tests])
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@dir, "Botofile")), root: @dir, warn_output: StringIO.new)

    app = boot.app(PROJECT, env_name: "development")

    assert_includes app.endpoints, Catalogo::Products::Show
  ensure
    boot&.shutdown
  end

  def test_generated_files_load_with_the_project
    generate(%w[schema catalogo product id:integer available_on:date?])
    generate(%w[model catalogo product name:string{120} --skip-repository --skip-migration])
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@dir, "Botofile")), root: @dir, warn_output: StringIO.new)

    boot.load(PROJECT)

    assert_equal Boto::Schema, Catalogo::ProductSchema.superclass
    # load prepares the models only; the app compiles them after its plugins start.
    assert_equal %i[id name created_at updated_at], Catalogo::Product.compile!.field_names
  ensure
    boot&.shutdown
  end

  def test_generated_operation_loads_with_the_project_and_is_not_implemented_yet
    generate(%w[operation catalogo create_product --skip-tests])
    boot = Boto::Boot.new(Boto::Botofile.load(File.join(@dir, "Botofile")), root: @dir, warn_output: StringIO.new)

    boot.load(PROJECT)

    assert_equal Boto::Operation, Catalogo::CreateProduct.superclass
    assert_raises(NotImplementedError) { Catalogo::CreateProduct.call }
    assert_raises(NoMethodError) { Catalogo::CreateProduct.new }
  ensure
    boot&.shutdown
  end
end
