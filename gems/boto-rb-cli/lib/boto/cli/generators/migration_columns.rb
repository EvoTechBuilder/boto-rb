# frozen_string_literal: true

module Boto
  module CLI
    module Generators
      # Turns the fields of a model or of `boto generate migration` into the column lines of its table, and the notes
      # about them. A reference gets a foreign key only when a migration of the project creates the referenced table;
      # otherwise it is a plain foreign key column with an index, and the note says so.
      class MigrationColumns
        SCALAR_MESSAGE = %(migration field "%s" must be a scalar type or references)
        PLAIN_COLUMN_TYPE = "integer"
        NOT_CREATED_NOTE = "note: %{table} is not created by a migration of %{project}, " \
                           "so %{key} has an index and no foreign key"

        # folder: the project's ProjectFolder; project: its name, for the note.
        def initialize(specs, folder:, project:)
          @specs = specs
          @folder = folder
          @project = project
        end

        def lines
          @specs.flat_map do |spec|
            check!(spec)
            column_lines(ModelField.new(spec))
          end
        end

        def notes = @specs.select(&:references?).reject { created?(it.name) }.map { note(it) }

        private

        def check!(spec)
          return if spec.storable? || spec.references?

          raise Error, format(SCALAR_MESSAGE, spec.name)
        end

        def column_lines(field)
          return [field.column] if !field.references? || created?(field.name)

          ["t.#{PLAIN_COLUMN_TYPE} :#{field.key}#{null_option(field)}", "t.index :#{field.key}"]
        end

        def created?(name) = @folder.table_created?(RepositoryBlueprint.table_for(name))

        def note(spec)
          format(NOT_CREATED_NOTE, table: RepositoryBlueprint.table_for(spec.name), project: @project,
                                   key: ModelField.new(spec).key)
        end

        # Same nullability as the model's columns: a required field is not null.
        def null_option(field) = field.required? ? ", null: false" : ", null: true"
      end
    end
  end
end
