# frozen_string_literal: true

module Boto
  module Types
    # A Boto::FormFile field: checks the size in bytes and is dumped as its filename, never as content.
    class File
      MUST_BE_FILE = "must be a file"
      TYPES_REQUIRED_MESSAGE = "Boto::FormFile fields need types:"
      TYPES_INVALID_MESSAGE = "types: must be a Symbol or a non-empty list of Strings"
      MIN_MESSAGE = "must have at least %s bytes"
      MAX_MESSAGE = "must have at most %s bytes"
      BOUNDS_MESSAGE = "min and max must be Integer greater than or equal to 0"
      BOUNDS_ORDER_MESSAGE = "min must be less than or equal to max"
      JSON_SCHEMA = { "type" => "string", "format" => "binary" }.freeze

      attr_reader :types, :json_schema

      def self.build(min:, max:, enum:, pattern:, types:)
        Types.reject_options!("files", enum:, pattern:)
        validate_bounds!(min, max)
        new(min:, max:, types: validate_types!(types))
      end

      def self.validate_bounds!(min, max)
        bounds = [min, max].compact
        raise ArgumentError, BOUNDS_MESSAGE unless bounds.all? { |bound| bound.is_a?(Integer) && bound >= 0 }
        raise ArgumentError, BOUNDS_ORDER_MESSAGE if min && max && min > max
      end

      def self.validate_types!(types)
        raise ArgumentError, TYPES_REQUIRED_MESSAGE if types.nil?
        return types if types.is_a?(Symbol)
        raise ArgumentError, TYPES_INVALID_MESSAGE unless types.is_a?(Array) && types.any? && types.all?(String)

        types.map { |type| type.dup.freeze }.freeze
      end

      def initialize(min:, max:, types:)
        @min = min
        @max = max
        @min_message = min && format(MIN_MESSAGE, min)
        @max_message = max && format(MAX_MESSAGE, max)
        @types = types
        @json_schema = JSON_SCHEMA
        freeze
      end

      def coerce(value)
        raise Invalid.single(MUST_BE_FILE) unless value.is_a?(Boto::FormFile)

        message = size_violation(value.size)
        raise Invalid.single(message) if message

        value
      end

      def dump(value)
        value.filename
      end

      private

      def size_violation(size)
        return @min_message if @min && size < @min

        @max_message if @max && size > @max
      end
    end
  end
end
