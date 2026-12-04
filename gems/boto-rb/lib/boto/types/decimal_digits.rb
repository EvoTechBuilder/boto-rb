# frozen_string_literal: true

module Boto
  module Types
    # precision and scale of a BigDecimal: checks the digits of a value and describes them in the JSON Schema.
    class DecimalDigits
      TYPE_MESSAGE = "precision and scale are only supported for BigDecimal"
      SCALE_REQUIRES_PRECISION_MESSAGE = "scale requires precision"
      PRECISION_MESSAGE = "precision must be a positive Integer"
      SCALE_MESSAGE = "scale must be an Integer from 0 to precision"
      SCALE_LIMIT_MESSAGE = "must have at most %d decimal places"
      INTEGER_LIMIT_MESSAGE = "must have at most %d digits before the decimal point"
      PRECISION_KEYWORD = "x-boto-precision"
      SCALE_KEYWORD = "x-boto-scale"

      attr_reader :precision, :scale, :json_keywords

      def self.build(type, precision:, scale:)
        return if precision.nil? && scale.nil?

        validate!(type, precision, scale)
        new(precision, scale || 0)
      end

      def self.validate!(type, precision, scale)
        raise ArgumentError, TYPE_MESSAGE unless type == BigDecimal
        raise ArgumentError, SCALE_REQUIRES_PRECISION_MESSAGE if precision.nil?
        raise ArgumentError, PRECISION_MESSAGE unless precision.is_a?(Integer) && precision.positive?
        raise ArgumentError, SCALE_MESSAGE unless scale.nil? || (scale.is_a?(Integer) && scale.between?(0, precision))
      end

      private_class_method :validate!

      def initialize(precision, scale)
        @precision = precision
        @scale = scale
        @integer_digits = precision - scale
        @scale_message = format(SCALE_LIMIT_MESSAGE, scale)
        @integer_message = format(INTEGER_LIMIT_MESSAGE, @integer_digits)
        @json_keywords = { "pattern" => json_pattern, PRECISION_KEYWORD => precision, SCALE_KEYWORD => scale }.freeze
        freeze
      end

      # value is a finite BigDecimal. The digit counts come from the exponent, so no string is built per value.
      def violation(value)
        return @scale_message if decimal_places(value) > @scale
        return @integer_message if integer_digits(value) > @integer_digits

        nil
      end

      private

      def integer_digits(value)
        [value.exponent, 0].max
      end

      def decimal_places(value)
        [value.n_significant_digits - value.exponent, 0].max
      end

      def json_pattern
        return "^-?\\d{1,#{@precision}}$".freeze if @scale.zero?
        return "^-?0(\\.\\d{1,#{@scale}})?$".freeze if @integer_digits.zero?

        "^-?\\d{1,#{@integer_digits}}(\\.\\d{1,#{@scale}})?$".freeze
      end
    end
  end
end
