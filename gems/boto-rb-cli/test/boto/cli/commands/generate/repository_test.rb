# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateRepositoryTest < Minitest::Test
  include GenerateCommandHelpers

  def test_repository_table_is_the_plural_that_references_use
    generate(%w[repository catalogo category --skip-tests])

    assert_includes read("apps/catalogo/repositories/category_repository.rb"), "  table :categories\n"
  end

  def test_repository_writes_the_source_and_its_test
    generate(%w[repository catalogo product])

    assert_equal "create apps/catalogo/repositories/product_repository.rb\n" \
                 "create apps/catalogo/test/repositories/product_repository_test.rb\n", @out.string
    assert_equal <<~RUBY, read("apps/catalogo/repositories/product_repository.rb")
      # frozen_string_literal: true

      class Catalogo::ProductRepository < Boto::Repository
        entity Catalogo::Product
        table :products
      end
    RUBY
    assert_equal <<~RUBY, read("apps/catalogo/test/repositories/product_repository_test.rb")
      # frozen_string_literal: true

      require "test_helper"

      class Catalogo::ProductRepositoryTest < Minitest::Test
        def test_create_and_find
          flunk "inside Catalogo::ProductRepository.transaction(rollback: :always) { ... }, create a record and assert it is found"
        end
      end
    RUBY
  end

  def test_repository_table_option_overrides_the_plural
    generate(%w[repository catalogo product --table items --skip-tests])

    assert_includes read("apps/catalogo/repositories/product_repository.rb"), "  table :items\n"
  end

  def test_repository_table_defaults_to_the_plural_of_the_last_segment
    generate(%w[repository catalogo shop/line --skip-tests])

    assert_includes read("apps/catalogo/repositories/shop/line_repository.rb"), "  table :lines\n"
  end

  def test_repository_name_with_the_suffix_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product_repository]) }

    assert_equal "repository names are entity names, so write product instead of product_repository", error.message
  end

  def test_repository_invalid_table_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product --table Items]) }

    assert_equal %(invalid table "Items" (use lowercase snake_case)), error.message
    refute File.exist?(File.join(@dir, "apps/catalogo/repositories/product_repository.rb"))
  end

  def test_table_option_only_applies_to_repository
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product --table items]) }

    assert_equal "--table only applies to repository", error.message
  end

  def test_repository_is_refused_when_another_folder_has_the_same_file
    path = "apps/catalogo/operations/product_repository.rb"
    FileUtils.mkdir_p(File.dirname(File.join(@dir, path)))
    File.write(File.join(@dir, path), "class Catalogo::ProductRepository; end\n")

    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product]) }

    assert_equal "Catalogo::ProductRepository already exists in #{path}", error.message
  end
end
