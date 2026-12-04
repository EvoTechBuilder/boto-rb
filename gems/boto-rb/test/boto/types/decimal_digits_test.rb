# frozen_string_literal: true

require "test_helper"

module Boto
  module Types
    class DecimalDigitsTest < Minitest::Test
      def digits(precision:, scale: nil)
        DecimalDigits.build(BigDecimal, precision:, scale:)
      end

      def violation(digits, value)
        digits.violation(BigDecimal(value))
      end

      def option_error(type: BigDecimal, precision: nil, scale: nil)
        error = assert_raises(ArgumentError) { DecimalDigits.build(type, precision:, scale:) }
        error.message
      end

      def test_invalid_options_raise_argument_error
        assert_equal "precision and scale are only supported for BigDecimal", option_error(type: String, precision: 2)
        assert_equal "scale requires precision", option_error(scale: 2)
        assert_equal "precision must be a positive Integer", option_error(precision: 0)
        assert_equal "scale must be an Integer from 0 to precision", option_error(precision: 3, scale: 4)
        assert_equal "scale must be an Integer from 0 to precision", option_error(precision: 3, scale: 1.5)
      end

      def test_no_options_build_nothing
        assert_nil DecimalDigits.build(BigDecimal, precision: nil, scale: nil)
      end

      def test_integer_and_decimal_digits_are_checked_separately
        digits = digits(precision: 10, scale: 2)
        assert_nil violation(digits, "12345678.99")
        assert_equal "must have at most 8 digits before the decimal point", violation(digits, "123456789.0")
        assert_equal "must have at most 2 decimal places", violation(digits, "1.234")
      end

      def test_negative_values_use_the_same_digit_rules
        digits = digits(precision: 10, scale: 2)
        assert_nil violation(digits, "-12345678.99")
        assert_equal "must have at most 2 decimal places", violation(digits, "-1.234")
      end

      def test_zero_and_fractions_below_one_pass
        digits = digits(precision: 10, scale: 2)
        assert_nil violation(digits, "0")
        assert_nil violation(digits, "0.5")
      end

      def test_trailing_zeros_do_not_count_as_decimal_places
        assert_nil violation(digits(precision: 3, scale: 1), "10.50")
      end

      def test_scale_zero_accepts_only_integers_within_precision
        digits = digits(precision: 3, scale: 0)
        assert_nil violation(digits, "999")
        assert_equal "must have at most 3 digits before the decimal point", violation(digits, "1000")
        assert_equal "must have at most 0 decimal places", violation(digits, "1.5")
      end

      def test_precision_equal_to_scale_accepts_only_fractions
        digits = digits(precision: 2, scale: 2)
        assert_nil violation(digits, "0.99")
        assert_equal "must have at most 0 digits before the decimal point", violation(digits, "1.0")
      end

      def test_json_pattern_for_each_shape
        assert_equal "^-?\\d{1,8}(\\.\\d{1,2})?$", digits(precision: 10, scale: 2).json_keywords["pattern"]
        assert_equal "^-?\\d{1,3}$", digits(precision: 3, scale: 0).json_keywords["pattern"]
        assert_equal "^-?0(\\.\\d{1,2})?$", digits(precision: 2, scale: 2).json_keywords["pattern"]
      end

      def test_json_schema_of_a_decimal_type_with_digits
        schema = Types.build(BigDecimal, precision: 10, scale: 2).json_schema
        assert_equal({ "type" => "string", "format" => "decimal", "pattern" => "^-?\\d{1,8}(\\.\\d{1,2})?$",
                       "x-boto-precision" => 10, "x-boto-scale" => 2 }, schema)
      end

      def test_json_schema_of_a_decimal_type_without_digits_is_unchanged
        assert_equal({ "type" => "string", "format" => "decimal" }, Types.build(BigDecimal).json_schema)
      end

      def test_types_build_rejects_digits_on_other_types
        error = assert_raises(ArgumentError) { Types.build(String, precision: 2) }
        assert_equal "precision and scale are only supported for BigDecimal", error.message
      end
    end
  end
end
