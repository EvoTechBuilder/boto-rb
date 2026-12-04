# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

# With a src/ folder the project keeps its code under src/, and its tests mirror that without the src/ name.
class Boto::CLI::GenerateSrcLayoutTest < Minitest::Test
  include GenerateCommandHelpers

  def setup
    super
    FileUtils.mkdir_p(File.join(@dir, "apps", PROJECT, "src"))
  end

  def test_model_source_goes_to_src_and_its_test_to_test
    generate(%w[model catalogo product --skip-repository --skip-migration])

    assert_includes @out.string, "create apps/catalogo/src/models/product.rb\n"
    assert_includes @out.string, "create apps/catalogo/test/models/product_test.rb\n"
    assert File.file?(File.join(@dir, "apps/catalogo/src/models/product.rb"))
  end

  def test_schema_source_goes_to_src_and_its_test_to_test
    generate(%w[schema catalogo product])

    assert_includes @out.string, "create apps/catalogo/src/schemas/product_schema.rb\n"
    assert_includes @out.string, "create apps/catalogo/test/schemas/product_schema_test.rb\n"
  end

  def test_endpoint_source_goes_to_src_and_its_test_to_test
    generate(%w[endpoint catalogo products/show get /products/:id])

    assert_includes @out.string, "create apps/catalogo/src/endpoints/products/show.rb\n"
    assert_includes @out.string, "create apps/catalogo/test/endpoints/products/show_test.rb\n"
  end

  def test_operation_source_goes_to_src_and_its_test_to_test
    generate(%w[operation catalogo create_product])

    assert_includes @out.string, "create apps/catalogo/src/operations/create_product.rb\n"
    assert_includes @out.string, "create apps/catalogo/test/operations/create_product_test.rb\n"
  end

  def test_repository_source_goes_to_src_and_its_test_to_test
    generate(%w[repository catalogo product])

    assert_equal "create apps/catalogo/src/repositories/product_repository.rb\n" \
                 "create apps/catalogo/test/repositories/product_repository_test.rb\n", @out.string
  end

  def test_endpoint_finds_a_schema_generated_in_src
    generate(%w[schema catalogo product --skip-tests])
    generate(%w[endpoint catalogo products/show get /products/:id --returns product --skip-tests])

    assert_includes read("apps/catalogo/src/endpoints/products/show.rb"), "  returns Catalogo::ProductSchema\n"
  end

  def test_endpoint_refusal_names_the_schema_path_in_src
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get /products/:id --returns prodcut]) }

    assert_equal %(unknown schema "prodcut" for --returns (no src/schemas/prodcut_schema.rb in catalogo)), error.message
  end
end
