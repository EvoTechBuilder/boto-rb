# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Turns the fields of `boto generate migration` into the column lines of its table, as the model writes them.
      # A reference without a local model is a plain foreign key column with an index, and no constraint.
      class MigrationColumns
        SCALAR_MESSAGE = %(migration field "%s" must be a scalar type or references)
        PLAIN_COLUMN_TYPE = "integer"

        def initialize(specs, folder:)
          @specs = specs
          @folder = folder
        end

        def lines
          @specs.flat_map do |spec|
            check!(spec)
            column_lines(ModelField.new(spec))
          end
        end

        private

        def check!(spec)
          return if spec.scalar? || spec.references?

          raise Error, format(SCALAR_MESSAGE, spec.name)
        end

        def column_lines(field)
          return [field.column] if !field.references? || @folder.model?(field.name)

          ["t.#{PLAIN_COLUMN_TYPE} :#{field.key}#{null_option(field)}", "t.index :#{field.key}"]
        end

        # Same nullability as the model's columns: a required field is not null.
        def null_option(field) = field.required? ? ", null: false" : ", null: true"
      end
    end
  end
end
