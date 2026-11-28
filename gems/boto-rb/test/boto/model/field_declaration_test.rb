# frozen_string_literal: true

require "test_helper"
require "bigdecimal"

module Boto
  class Model
    class FieldDeclarationTest < Minitest::Test
      def declare(&block)
        Class.new(Boto::Model, &block)
      end

      def assert_declaration_error(message, &block)
        error = assert_raises(ArgumentError) { declare(&block) }

        assert_match(message, error.message)
      end

      def test_reserved_names_are_rejected
        %i[with to_h hash inspect freeze __boto_x].each do |name|
          assert_declaration_error(/reserved field name/) { field name, String }
        end
      end

      def test_invalid_names_are_rejected
        ["Name", "9x", "a-b", ""].each do |name|
          assert_declaration_error(/invalid field name/) { field name, String }
        end
      end

      def test_duplicate_field_is_rejected
        assert_declaration_error(/duplicate field name/) do
          field :name, String
          field :name, String
        end
      end

      def test_declaring_an_implicit_field_is_rejected_at_compile
        klass = declare { field :id, Integer }

        error = assert_raises(ArgumentError) { klass.compile! }

        assert_match(/duplicate field id/, error.message)
      end

      def test_unsupported_types_are_rejected
        assert_declaration_error(/unsupported model type/) { field :tags, [String] }
      end

      def test_precision_and_scale_are_only_for_bigdecimal
        assert_declaration_error(/only supported for BigDecimal/) { field :name, String, precision: 10 }
      end

      def test_scale_requires_precision
        assert_declaration_error(/scale requires precision/) { field :price, BigDecimal, scale: 2 }
      end

      def test_scale_must_fit_precision
        assert_declaration_error(/scale must be an Integer from 0 to precision/) do
          field :price, BigDecimal, precision: 4, scale: 5
        end
      end

      def test_precision_must_be_positive_integer
        assert_declaration_error(/precision must be a positive Integer/) { field :price, BigDecimal, precision: 0 }
      end

      def test_text_is_only_for_string
        assert_declaration_error(/text is only supported for String/) { field :count, Integer, text: true }
      end

      def test_text_must_be_boolean
        assert_declaration_error(/text must be true or false/) { field :body, String, text: "yes" }
      end

      def test_timestamps_must_be_boolean
        assert_raises(ArgumentError) { declare { timestamps "no" } }
      end

      def test_metadata_keeps_declared_options
        definitions = ModelTestShop::Product.field_definitions
        price = definitions.find { |definition| definition.name == :price }
        description = definitions.find { |definition| definition.name == :description }

        assert_equal BigDecimal, price.type
        assert_equal [10, 2], [price.precision, price.scale]
        assert_equal({ min: 0 }, price.constraints)
        assert_equal true, description.text
        refute description.required
      end

      def test_text_defaults_to_false_and_precision_to_nil
        name = ModelTestShop::Product.field_definitions.find { |definition| definition.name == :name }

        assert_equal false, name.text
        assert_nil name.precision
      end
    end
  end
end
