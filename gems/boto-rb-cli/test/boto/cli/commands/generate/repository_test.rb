# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateRepositoryTest < Minitest::Test
  include GenerateCommandHelpers

  def test_repository_table_is_the_plural_that_references_use
    generate(%w[repository catalogo category --skip-tests])

    assert_includes read("apps/catalogo/src/repositories/category_repository.rb"), "  table :categories\n"
  end

  def test_repository_writes_the_source_and_its_test
    generate(%w[repository catalogo product])

    assert_equal "create apps/catalogo/src/repositories/product_repository.rb\n" \
                 "create apps/catalogo/test/repositories/product_repository_test.rb\n", @out.string
    assert_equal <<~RUBY, read("apps/catalogo/src/repositories/product_repository.rb")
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
          flunk "inside Catalogo::ProductRepository.test_transaction { ... }, create a record and assert it is found"
        end
      end
    RUBY
  end

  def test_repository_source_has_no_class_methods
    generate(%w[repository catalogo product --skip-tests])

    refute_includes read("apps/catalogo/src/repositories/product_repository.rb"), "def self."
  end

  def test_repository_table_option_overrides_the_plural
    generate(%w[repository catalogo product --table items --skip-tests])

    assert_includes read("apps/catalogo/src/repositories/product_repository.rb"), "  table :items\n"
  end

  def test_repository_table_defaults_to_the_plural_of_the_last_segment
    generate(%w[repository catalogo shop/line --skip-tests])

    assert_includes read("apps/catalogo/src/repositories/shop/line_repository.rb"), "  table :lines\n"
  end

  def test_repository_name_with_the_suffix_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product_repository]) }

    assert_equal "repository names are entity names, so write product instead of product_repository", error.message
  end

  def test_repository_invalid_table_is_refused
    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product --table Items]) }

    assert_equal %(invalid table "Items" (use lowercase snake_case)), error.message
    refute File.exist?(File.join(@dir, "apps/catalogo/src/repositories/product_repository.rb"))
  end

  def test_table_option_only_applies_to_repository
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product --table items]) }

    assert_equal "--table only applies to repository and migration", error.message
  end

  def test_model_option_wraps_the_model_of_a_referenced_project
    add_catalog_with_product

    generate(%w[repository sales product --model catalog/product --skip-tests])

    assert_equal <<~RUBY, read("apps/sales/src/repositories/product_repository.rb")
      # frozen_string_literal: true

      class Sales::ProductRepository < Boto::Repository
        entity Catalog::Product
        table :products
      end
    RUBY
  end

  def test_model_option_takes_the_table_of_the_model_not_of_the_repository_name
    add_catalog_with_product

    generate(%w[repository sales item --model catalog/product --skip-tests])

    assert_includes read("apps/sales/src/repositories/item_repository.rb"), "  entity Catalog::Product\n"
    assert_includes read("apps/sales/src/repositories/item_repository.rb"), "  table :products\n"
  end

  def test_model_option_table_overrides_the_model_table
    add_catalog_with_product

    generate(%w[repository sales product --model catalog/product --table items --skip-tests])

    assert_includes read("apps/sales/src/repositories/product_repository.rb"), "  table :items\n"
  end

  def test_model_option_refuses_a_project_that_is_not_referenced
    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product --model pedidos/product]) }

    assert_equal "pedidos is not referenced by catalogo (boto ref catalogo pedidos)", error.message
    refute File.exist?(File.join(@dir, "apps/catalogo/src/repositories/product_repository.rb"))
  end

  def test_model_option_refuses_a_model_that_was_not_generated
    add_library("catalog")
    Boto::CLI::Commands::Add.new(%w[webapi sales --refs catalog], cwd: @dir, out: @out, err: @err).call

    error = assert_raises(Boto::CLI::Error) { generate(%w[repository sales product --model catalog/product]) }

    assert_equal %(unknown model "catalog/product" (generate it first)), error.message
    refute File.exist?(File.join(@dir, "apps/sales/src/repositories/product_repository.rb"))
  end

  def test_model_option_only_applies_to_repository
    error = assert_raises(Boto::CLI::Error) { generate(%w[model catalogo product --model catalogo/product]) }

    assert_equal "--model only applies to repository", error.message
  end

  def test_model_option_needs_a_project_and_a_model
    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product --model catalog]) }

    assert_equal "--model takes <project>/<model>, like catalog/product", error.message
  end


  def test_repository_is_refused_when_another_folder_has_the_same_file
    path = "apps/catalogo/src/operations/product_repository.rb"
    FileUtils.mkdir_p(File.dirname(File.join(@dir, path)))
    File.write(File.join(@dir, path), "class Catalogo::ProductRepository; end\n")

    error = assert_raises(Boto::CLI::Error) { generate(%w[repository catalogo product]) }

    assert_equal "Catalogo::ProductRepository already exists in #{path}", error.message
  end

  private

  # A library with a generated product, referenced by the webapi sales.
  def add_catalog_with_product
    add_library("catalog")
    Boto::CLI::Commands::Add.new(%w[webapi sales --refs catalog], cwd: @dir, out: @out, err: @err).call
    generate(%w[model catalog product name:string{120} price:decimal{10,2}])
    @out = StringIO.new
  end
end
