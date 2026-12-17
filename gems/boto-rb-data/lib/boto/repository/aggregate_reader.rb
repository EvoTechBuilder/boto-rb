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
      NO_GROUPS = [].freeze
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

      # The decoders of the row: the group columns first, then the aggregate's own (as a values query has them).
      def decoders(function, name, groups = NO_GROUPS)
        decoder = @value_reader.decoders_for([name]) if DECODED_FUNCTIONS.include?(function)
        return decoder if groups.empty?

        @value_reader.decoders_for(groups) + [decoder&.first]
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

      # One value per group, keyed by the group column (or an Array of them). A group always has rows, so a sum of
      # nothing is nil here, not the zero of the type.
      def read_grouped(function, name, groups, rows)
        converted = @value_reader.convert(rows, groups + [decoded_name(function, name)])
        converted.to_h { [Boto::Orm::Query::Grouping.key_of(it), grouped_value(function, name, it.last)] }
      end

      private

      def decoded_name(function, name) = DECODED_FUNCTIONS.include?(function) ? name : nil

      def grouped_value(function, name, value)
        function == :average ? average(name, value) : value
      end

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
