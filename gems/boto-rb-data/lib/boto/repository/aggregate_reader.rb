# frozen_string_literal: true

require "bigdecimal"

module Boto
  class Repository
    # Reads the value of an aggregate final with the Ruby type of its field. The types come from the model, so a sum or
    # an average of a text field is refused before any SQL. Built once per repository, with the row reader.
    class AggregateReader
      NUMERIC_TYPES = [Integer, BigDecimal, Float].freeze
      NUMERIC_FUNCTIONS = %i[sum average].freeze
      DECODED_FUNCTIONS = %i[sum minimum maximum].freeze
      DECIMAL_ZERO = BigDecimal("0").freeze
      FLOAT_ZERO = 0.0
      INTEGER_ZERO = 0
      # Keys are the Ruby types of the fields: an empty sum takes the zero of its field's type, Integer otherwise.
      ZEROS = { BigDecimal => DECIMAL_ZERO, Float => FLOAT_ZERO }.freeze

      def initialize(mapper:, value_reader:)
        @mapper = mapper
        @value_reader = value_reader
      end

      def check!(function, name)
        return unless NUMERIC_FUNCTIONS.include?(function)

        type = @mapper.type_of(name)
        return if type.nil? || NUMERIC_TYPES.include?(type)

        raise ArgumentError, "#{function} needs a numeric field, and #{name} is #{type}"
      end

      # The column's decoder, as a values query has it, for the functions that return the column's own type.
      def decoders(function, name)
        @value_reader.decoders_for([name]) if DECODED_FUNCTIONS.include?(function)
      end

      def read(function, name, rows)
        value = rows.first.first
        case function
        when :count then value
        when :average then average(name, value)
        when :sum then value.nil? ? zero(name) : value
        else @value_reader.convert(rows, [name]).first.first
        end
      end

      private

      # SQLite's AVG is always a Float, and PostgreSQL's is a numeric (a BigDecimal) for integer and decimal fields.
      def average(name, value)
        return value if value.nil?
        return Float(value) if @mapper.type_of(name) == Float

        value.is_a?(BigDecimal) ? value : BigDecimal(value.to_s)
      end

      def zero(name) = ZEROS.fetch(@mapper.type_of(name), INTEGER_ZERO)
    end
  end
end
