# frozen_string_literal: true

# The scalar constants below are read when the file loads, so their libraries are required here, not by the app.
require "bigdecimal"
require "date"

module Boto
  module Web
    module Compiler
      # Declared Boto types (String, [Schema], ...) as the compiler's internal types:
      # symbols for scalars, [:list, T] and [:schema, Klass]. :any and nil (unknown) are never operated on.
      module TypeMap
        SCALARS = {
          String => :string, Integer => :integer, Float => :float, BigDecimal => :decimal,
          Boto::Boolean => :boolean, Date => :date, Time => :time
        }.freeze
        SCALAR_TYPES = [*SCALARS.values, :nil].freeze
        NOT_OPERABLE = [nil, :any, :server].freeze

        module_function

        def of(declared)
          return [:list, of(declared.first)] if declared.is_a?(Array)
          return [:schema, declared] if schema_class?(declared)

          SCALARS[declared]
        end

        def schema_class?(declared) = declared.is_a?(Class) && declared < Boto::Schema

        def schema_type?(type) = type.is_a?(Array) && type.first == :schema

        def list_type?(type) = type.is_a?(Array) && type.first == :list

        def element(type) = list_type?(type) ? type[1] : nil

        def scalar?(type) = SCALAR_TYPES.include?(type)

        def operable?(type) = !NOT_OPERABLE.include?(type)
      end
    end
  end
end
