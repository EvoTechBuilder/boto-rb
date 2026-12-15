# frozen_string_literal: true

require "test_helper"
require "support/generate_command_helpers"

class Boto::CLI::GenerateSchemaTest < Minitest::Test
  include GenerateCommandHelpers

  def test_schema_writes_the_source_and_its_test_in_order
    generate(%w[schema catalogo product id:integer name:string tags:[string] available_on:date?])

    assert_equal "create #{SCHEMA_PATH}\ncreate #{SCHEMA_TEST_PATH}\n", @out.string
    assert_equal <<~RUBY, read(SCHEMA_PATH)
      # frozen_string_literal: true

      class Catalogo::ProductSchema < Boto::Schema
        field :id, Integer
        field :name, String
        field :tags, [String]
        field :available_on, Date, required: false
      end
    RUBY
  end

  def test_local_time_field_is_declared_as_a_local_time
    generate(%w[schema catalogo product starts_at:local_time])

    assert_includes read(SCHEMA_PATH), "  field :starts_at, Boto::LocalTime\n"
  end

  def test_schema_test_has_flunk_placeholders
    generate(%w[schema catalogo product id:integer])

    assert_equal <<~RUBY, read(SCHEMA_TEST_PATH)
      # frozen_string_literal: true

      require "test_helper"

      class Catalogo::ProductSchemaTest < Minitest::Test
        def test_coerces_a_valid_input
          flunk "write a valid input for Catalogo::ProductSchema.coerce and assert the result"
        end

        def test_rejects_an_invalid_input
          flunk "assert_raises(Boto::Types::Invalid) { Catalogo::ProductSchema.coerce(...) } with an invalid input"
        end
      end
    RUBY
  end

  def test_schema_without_fields_has_an_example_comment
    generate(%w[schema catalogo product])

    assert_equal <<~RUBY, read(SCHEMA_PATH)
      # frozen_string_literal: true

      class Catalogo::ProductSchema < Boto::Schema
        # field :name, String
      end
    RUBY
  end

  def test_schema_name_with_folder_goes_to_a_nested_constant
    generate(%w[schema catalogo orders/item])

    assert_includes @out.string, "create apps/catalogo/src/schemas/orders/item_schema.rb\n"
    assert_includes read("apps/catalogo/src/schemas/orders/item_schema.rb"), "class Catalogo::Orders::ItemSchema < Boto::Schema"
    assert_includes read("apps/catalogo/test/schemas/orders/item_schema_test.rb"), "class Catalogo::Orders::ItemSchemaTest"
  end

  def test_field_referencing_an_existing_schema_is_accepted
    generate(%w[schema catalogo category --skip-tests])
    generate(%w[schema catalogo product category:category categories:[category]])

    assert_includes read(SCHEMA_PATH), "field :category, Catalogo::CategorySchema"
    assert_includes read(SCHEMA_PATH), "field :categories, [Catalogo::CategorySchema]"
  end

  def test_string_size_and_decimal_precision_are_declared
    generate(%w[schema catalogo product name:string{120} price:decimal{10,2}])

    assert_includes read(SCHEMA_PATH), "field :name, String, max: 120"
    assert_includes read(SCHEMA_PATH), "field :price, BigDecimal, precision: 10, scale: 2"
  end
end
