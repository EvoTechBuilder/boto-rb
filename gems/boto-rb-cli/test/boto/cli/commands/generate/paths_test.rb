# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GeneratePathsTest < Minitest::Test
  include GenerateCommandHelpers

  def test_model_goes_to_the_declared_folder_and_its_test_mirrors_it
    declare_paths(models: "domain/models")

    generate(%w[model catalogo order total:decimal{10,2}], clock: clock_at(CLOCK_TIME))

    assert_path_exists File.join(@dir, "apps/catalogo/domain/models/order.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/domain/models/order_test.rb")
    refute_path_exists File.join(@dir, "apps/catalogo/models/order.rb")
  end

  def test_schema_goes_to_the_declared_folder
    declare_paths(schemas: "contracts")

    generate(%w[schema catalogo product id:integer])

    assert_path_exists File.join(@dir, "apps/catalogo/contracts/product_schema.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/contracts/product_schema_test.rb")
  end

  def test_operation_goes_to_the_declared_folder
    declare_paths(operations: "use_cases")

    generate(%w[operation catalogo create_product])

    assert_path_exists File.join(@dir, "apps/catalogo/use_cases/create_product.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/use_cases/create_product_test.rb")
  end

  def test_endpoint_goes_to_the_declared_folder
    declare_paths(endpoints: "http/endpoints")

    generate(%w[endpoint catalogo products/index get /products --no-returns])

    assert_path_exists File.join(@dir, "apps/catalogo/http/endpoints/products/index.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/http/endpoints/products/index_test.rb")
  end

  def test_repository_goes_to_the_declared_folder_and_its_test_mirrors_it
    declare_paths(repositories: "infra/repositories")

    generate(%w[repository catalogo product])

    assert_path_exists File.join(@dir, "apps/catalogo/infra/repositories/product_repository.rb")
    assert_path_exists File.join(@dir, "apps/catalogo/test/infra/repositories/product_repository_test.rb")
  end

  def test_migration_goes_to_the_declared_folder
    declare_paths(migrations: "infra/db/migrations")

    generate(%w[migration catalogo create_products], clock: clock_at(CLOCK_TIME))

    assert_path_exists File.join(@dir, "apps/catalogo/infra/db/migrations/20261127130509_create_products.rb")
    refute_path_exists File.join(@dir, PRODUCT_MIGRATION_PATH)
  end
end
