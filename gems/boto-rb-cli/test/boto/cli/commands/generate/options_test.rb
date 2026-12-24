# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateOptionsTest < Minitest::Test
  include GenerateCommandHelpers

  def test_boto_project_is_the_project_when_it_is_left_out
    generate(%w[model order total:decimal{10,2}], env: { "BOTO_PROJECT" => PROJECT })

    assert_path_exists File.join(@dir, "apps/catalogo/src/models/order.rb")
    refute_path_exists File.join(@dir, "apps/pedidos/src/models/order.rb")
  end

  def test_project_argument_wins_over_boto_project
    generate(%w[schema pedidos product id:integer], env: { "BOTO_PROJECT" => PROJECT })

    assert_path_exists File.join(@dir, "apps/pedidos/src/schemas/product_schema.rb")
    refute_path_exists File.join(@dir, "apps/catalogo/src/schemas/product_schema.rb")
  end

  def test_unknown_boto_project_is_an_error
    error = assert_raises(Boto::CLI::Error) do
      generate(%w[schema product id:integer], env: { "BOTO_PROJECT" => "nope" })
    end

    assert_equal %(unknown project "nope" (from BOTO_PROJECT)), error.message
  end

  def test_missing_project_without_boto_project_is_an_error
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema product id:integer]) }

    assert_equal %(unknown project "product"), error.message
  end

  def test_skip_tests_writes_only_the_source
    generate(%w[schema catalogo product --skip-tests])

    assert_equal "create #{SCHEMA_PATH}\n", @out.string
    refute_path_exists File.join(@dir, SCHEMA_TEST_PATH)
  end

  def test_botofile_generators_tests_false_skips_tests_of_every_project
    use_botofile(<<~BOTOFILE)
      solution "shop"

      generators tests: false

      project "catalogo", template: :webapi
      project "pedidos", template: :webapi
    BOTOFILE

    generate(%w[schema catalogo product])

    refute_path_exists File.join(@dir, SCHEMA_TEST_PATH)
  end

  def test_project_generators_tests_true_overrides_the_solution_default
    use_botofile(<<~BOTOFILE)
      solution "shop"

      generators tests: false

      project "catalogo", template: :webapi
      project "pedidos", template: :webapi, generators: { tests: true }
    BOTOFILE

    generate(%w[schema pedidos product])

    assert_path_exists File.join(@dir, "apps/pedidos/test/schemas/product_schema_test.rb")
  end

  def test_existing_file_is_refused_before_anything_is_written
    generate(%w[schema catalogo product --skip-tests])

    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product]) }

    assert_equal "#{SCHEMA_PATH} already exists (use --force to overwrite)", error.message
    refute_path_exists File.join(@dir, SCHEMA_TEST_PATH)
  end

  def test_force_overwrites_existing_files
    generate(%w[schema catalogo product id:integer])
    generate(%w[schema catalogo product name:string --force])

    assert_includes read(SCHEMA_PATH), "field :name, String"
    refute_includes read(SCHEMA_PATH), "field :id"
  end

  def test_unknown_project_is_an_error
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema nope product]) }

    assert_equal %(unknown project "nope"), error.message
  end

  def test_unknown_generator_lists_the_available_ones
    error = assert_raises(Boto::CLI::Error) { generate(%w[widget catalogo show]) }

    assert_equal %(unknown generator "widget" (available: schema, model, endpoint, operation, view, component, repository, migration, storage, oidc-login, job, step)),
                 error.message
  end

  def test_a_field_expanded_by_the_shell_says_to_quote_it
    error = assert_raises(Boto::CLI::Error) do
      generate(%w[schema catalogo product price:decimal10 price:decimal2])
    end

    assert_includes error.message, "quote the field, as in 'price:decimal{10,2}'"
  end

  def test_unknown_field_type_is_refused_before_anything_is_written
    error = assert_raises(Boto::CLI::Error) { generate(%w[schema catalogo product price:money]) }

    assert_equal %(unknown type "money" for field "price" (use string, text, integer, bigint, float, decimal, boolean, date, time, local_time, json, uuid, [type] or the name of a schema of the project)),
                 error.message
    refute_path_exists File.join(@dir, SCHEMA_PATH)
  end
end
