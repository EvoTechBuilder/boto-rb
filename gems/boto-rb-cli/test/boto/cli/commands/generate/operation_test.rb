# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateOperationTest < Minitest::Test
  include GenerateCommandHelpers

  def test_operation_refuses_fields
    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo create_product name:string]) }

    assert_equal "operation takes no fields", error.message
    refute_path_exists File.join(@dir, OPERATION_PATH)
  end

  def test_operation_writes_the_module_and_its_test
    generate(%w[operation catalogo create_product])

    assert_equal "create #{OPERATION_PATH}\ncreate #{OPERATION_TEST_PATH}\n", @out.string
    assert_equal <<~RUBY, read(OPERATION_PATH)
      # frozen_string_literal: true

      class Catalogo::CreateProduct < Boto::Operation
        def call
          raise NotImplementedError, "Catalogo::CreateProduct#call"
        end
      end
    RUBY
    assert_equal <<~RUBY, read(OPERATION_TEST_PATH)
      # frozen_string_literal: true

      require "test_helper"

      class Catalogo::CreateProductTest < Minitest::Test
        def test_call
          flunk "call Catalogo::CreateProduct.call(input) and assert result.success? and result.value"
        end
      end
    RUBY
  end

  def test_operation_refuses_a_name_with_a_folder
    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo products/create]) }

    assert_equal "operation names are verbs without folders, e.g. create_product", error.message
    assert_empty @out.string
  end

  def test_operation_is_allowed_in_a_library
    add_library("dominio")

    generate(%w[operation dominio create_product --skip-tests])

    assert_path_exists File.join(@dir, "libs/dominio/src/operations/create_product.rb")
  end

  def test_operation_is_refused_when_a_model_has_the_same_constant
    generate(%w[model catalogo create_product --skip-tests])

    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo create_product]) }

    assert_equal "Catalogo::CreateProduct already exists in apps/catalogo/src/models/create_product.rb", error.message
    refute_path_exists File.join(@dir, OPERATION_PATH)
  end

  def test_operation_is_refused_when_a_repository_has_the_same_constant
    path = "apps/catalogo/src/repositories/thing_repository.rb"
    FileUtils.mkdir_p(File.dirname(File.join(@dir, path)))
    File.write(File.join(@dir, path), "class Catalogo::ThingRepository; end\n")

    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo thing_repository]) }

    assert_equal "Catalogo::ThingRepository already exists in #{path}", error.message
    refute_path_exists File.join(@dir, "apps/catalogo/src/operations/thing_repository.rb")
  end

  def test_endpoint_is_refused_when_an_operation_has_the_same_constant
    generate(%w[operation catalogo create_product --skip-tests])

    error = assert_raises(Boto::CLI::Error) { generate(%w[endpoint catalogo create_product get /x]) }

    assert_equal "Catalogo::CreateProduct already exists in apps/catalogo/src/operations/create_product.rb",
                 error.message
  end

  def test_force_replaces_the_operation_but_not_a_clash_in_another_folder
    generate(%w[operation catalogo create_product --skip-tests])
    generate(%w[operation catalogo create_product --force])
    File.delete(File.join(@dir, OPERATION_PATH))
    generate(%w[model catalogo create_product --skip-tests])

    error = assert_raises(Boto::CLI::Error) { generate(%w[operation catalogo create_product --force]) }

    assert_equal "Catalogo::CreateProduct already exists in apps/catalogo/src/models/create_product.rb", error.message
  end
end
