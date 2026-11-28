# frozen_string_literal: true

module Boto
  class Model
    # Options that only shape the database column. Checked at declaration, so a bad one fails at boot.
    module DatabaseOptions
      def self.validate!(type, precision:, scale:, text:)
        validate_numeric!(type, precision, scale)
        validate_text!(type, text)
      end

      def self.validate_numeric!(type, precision, scale)
        return if precision.nil? && scale.nil?
        raise ArgumentError, "precision and scale are only supported for BigDecimal" unless type == BigDecimal
        raise ArgumentError, "scale requires precision" if scale && precision.nil?
        raise ArgumentError, "precision must be a positive Integer" unless positive_integer?(precision)
        raise ArgumentError, "scale must be an Integer from 0 to precision" unless scale.nil? || scale_in_range?(scale, precision)
      end

      def self.validate_text!(type, text)
        raise ArgumentError, "text must be true or false" unless [true, false].include?(text)
        raise ArgumentError, "text is only supported for String" if text && type != String
      end

      def self.positive_integer?(value)
        value.is_a?(Integer) && value.positive?
      end

      def self.scale_in_range?(scale, precision)
        scale.is_a?(Integer) && scale.between?(0, precision)
      end

      private_class_method :validate_numeric!, :validate_text!, :positive_integer?, :scale_in_range?
    end
  end
end
