# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateEndpointActionsTest < Minitest::Test
  include GenerateCommandHelpers

  def test_each_action_derives_its_verb_route_and_schemas
    generate_product_schemas
    action_lines.each do |action, lines|
      generate(["endpoint", PROJECT, "products/#{action}", "--skip-tests"])

      source = read("apps/catalogo/src/endpoints/products/#{action}.rb")
      lines.each { assert_includes source, "#{_1}\n", "#{action} should have #{_1}" }
    end
  end

  def test_destroy_has_neither_body_nor_returns
    generate_product_schemas
    generate(%w[endpoint catalogo products/destroy --skip-tests])

    refute_match(/^  (body|returns) /, read("apps/catalogo/src/endpoints/products/destroy.rb"))
    assert_equal "create apps/catalogo/src/endpoints/products/destroy.rb\nendpoint DELETE /products/:id\n", @out.string
  end

  def test_missing_schemas_are_left_out_with_a_notice
    generate(%w[endpoint catalogo products/create --skip-tests])

    refute_match(/^  (body|returns) /, read("apps/catalogo/src/endpoints/products/create.rb"))
    assert_includes @out.string, "skip --body product_input (no src/schemas/product_input_schema.rb)\n"
    assert_includes @out.string, "skip --returns product (no src/schemas/product_schema.rb)\n"
    assert_includes @out.string, "endpoint POST /products\n"
  end

  def test_explicit_schema_option_wins_over_the_deduced_one
    generate_product_schemas
    generate(%w[schema catalogo other --skip-tests])
    generate(%w[endpoint catalogo products/show --returns other --skip-tests])

    assert_includes read("apps/catalogo/src/endpoints/products/show.rb"), "  returns Catalogo::OtherSchema\n"
    refute_includes @out.string, "skip"
  end

  def test_no_body_and_no_returns_switch_the_deduction_off
    generate_product_schemas
    generate(%w[endpoint catalogo products/create --no-body --no-returns --skip-tests])

    refute_match(/^  (body|returns) /, read(CREATE_ENDPOINT_PATH))
    assert_equal "create apps/catalogo/src/endpoints/products/create.rb\nendpoint POST /products\n", @out.string
  end

  def test_explicit_form_deduces_no_schemas
    generate_product_schemas
    generate(%w[endpoint catalogo products/show get /products/:id --skip-tests])

    refute_match(/^  (body|returns) /, read(ENDPOINT_PATH))
    assert_equal "create apps/catalogo/src/endpoints/products/show.rb\nendpoint GET /products/:id\n", @out.string
  end

  def test_convention_prints_the_summary_line_with_its_schemas
    generate_product_schemas
    generate(%w[endpoint catalogo products/update --skip-tests])

    assert_includes @out.string, "endpoint PATCH /products/:id  body: product_input  returns: product\n"
  end

  def test_unknown_action_without_a_verb_is_an_error
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/publish]) }

    assert_equal 'unknown action "publish" for products/publish; known actions: index, show, create, update, ' \
                 "destroy, search. Otherwise pass the verb and path: " \
                 "boto g endpoint catalogo products/publish post /products/publish", error.message
    refute File.exist?(File.join(@dir, "apps/catalogo/src/endpoints/products/publish.rb"))
  end

  def test_explicit_form_without_a_path_shows_the_endpoint_usage
    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo products/show get]) }

    assert_equal Boto::CLI::Generators::EndpointBuilder::USAGE, error.message
  end

  def test_help_lists_the_endpoint_actions_and_examples
    help = Boto::CLI::Commands::Generate.help

    assert_includes help, "  index   GET     /products\n"
    assert_includes help, "  search  QUERY   /products/search\n"
    assert_includes help, "boto g endpoint catalogo products/show\n"
    assert_includes help, "boto g endpoint catalogo products/publish post /products/:id/publish"
    assert_includes help, "--no-returns"
  end
end
