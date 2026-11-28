# frozen_string_literal: true

module Boto
  class Repository
    # Checks a model against the table the boot found: each column's type, and the repository of each belongs_to.
    # Missing columns are reported by the mapper, so they are skipped here.
    class ModelSchema
      def initialize(model, table, schema)
        @model = model
        @table = table
        @schema = schema
      end

      def errors = type_errors + repository_errors

      private

      def type_errors
        @model.field_definitions.filter_map do |definition|
          column = @schema[definition.name]
          next if column.nil? || ColumnTypes.compatible?(definition.type, column)

          %(column "#{definition.name}" of #{@model} must be #{ColumnTypes.expected(definition.type)}, ) +
            %(but table #{@table} has #{column[:db_type] || column[:type]})
        end
      end

      def repository_errors
        @model.associations.select(&:belongs_to?).filter_map do |association|
          next if ModelLookup.find(association.target)

          %(#{@model}.#{association.name} needs the repository #{ModelLookup.path(association.target)})
        end
      end
    end
  end
end
