# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateEndpointVersionsTest < Minitest::Test
  include GenerateCommandHelpers

  def test_schema_in_a_version_folder_goes_to_its_schemas_folder
    generate(%w[schema catalogo v2/product name:string])

    assert_equal "create apps/catalogo/src/schemas/v2/product_schema.rb\ncreate apps/catalogo/test/schemas/v2/product_schema_test.rb\n",
                 @out.string
    assert_includes read("apps/catalogo/src/schemas/v2/product_schema.rb"), "class Catalogo::V2::ProductSchema < Boto::Schema\n"
  end

  def test_versioned_endpoint_declares_the_route_without_the_version
    generate(%w[endpoint catalogo v2/products/show --skip-tests])

    source = read("apps/catalogo/src/endpoints/v2/products/show.rb")
    assert_includes source, "class Catalogo::V2::Products::Show < Boto::Endpoint\n  get \"/products/:id\"\n"
    assert_equal "create apps/catalogo/src/endpoints/v2/products/show.rb\n" \
                 "skip --returns product (no src/schemas/v2/product_schema.rb or src/schemas/product_schema.rb)\n" \
                 "endpoint GET /v2/products/:id\n", @out.string
  end

  def test_explicit_route_repeating_the_version_folder_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo v2/products/show get /v2/products/:id]) }

    assert_equal "route /v2/products/:id already starts with /v2; the v2/ folder adds it, declare /products/:id",
                 error.message
  end

  def test_versioned_endpoint_test_requests_the_versioned_path
    generate(%w[endpoint catalogo v2/products/show])

    assert_includes read("apps/catalogo/test/endpoints/v2/products/show_test.rb"),
                    %(get(\n      "/v2/products/1",\n      "HTTP_AUTHORIZATION" => "Bearer test-token"\n    ))
  end

  def test_versioned_endpoint_deduces_the_schema_from_its_version_folder_first
    generate_product_schemas
    generate(%w[schema catalogo v2/product --skip-tests])
    generate(%w[endpoint catalogo v2/products/show --skip-tests])

    assert_includes read("apps/catalogo/src/endpoints/v2/products/show.rb"), "  returns Catalogo::V2::ProductSchema\n"
    assert_includes @out.string, "endpoint GET /v2/products/:id  returns: v2/product\n"
  end

  def test_versioned_endpoint_falls_back_to_the_unversioned_schema
    generate_product_schemas
    generate(%w[endpoint catalogo v2/products/show --skip-tests])

    assert_includes read("apps/catalogo/src/endpoints/v2/products/show.rb"), "  returns Catalogo::ProductSchema\n"
  end

  def test_versioned_endpoint_notice_lists_both_schema_paths
    generate(%w[endpoint catalogo v2/products/show --skip-tests])

    assert_includes @out.string,
                    "skip --returns product (no src/schemas/v2/product_schema.rb or src/schemas/product_schema.rb)\n"
  end

  def test_explicit_schema_of_a_version_folder_is_accepted
    generate(%w[schema catalogo v2/product --skip-tests])
    generate(%w[endpoint catalogo products/show --returns v2/product --skip-tests])

    assert_includes read(ENDPOINT_PATH), "  returns Catalogo::V2::ProductSchema\n"
  end
end
