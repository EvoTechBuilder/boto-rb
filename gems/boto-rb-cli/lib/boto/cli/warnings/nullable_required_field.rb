# frozen_string_literal: true

module Boto
  module CLI
    module Warnings
      # A required field of a model whose column accepts NULL: the schema is looser than the model, so every read
      # checks the field on each row. Only warns; nothing here fails.
      class NullableRequiredField
        MESSAGE = "%<repository>s: field :%<field>s is required, but column %<table>s.%<column>s accepts NULL; " \
                  "reads check it on every row (add null: false in a migration)"

        # database: the project's Boto::Orm pool, nil when it has none, which means no warnings.
        def initialize(repositories:, database:)
          @repositories = repositories
          @database = database
        end

        def warnings
          return [] unless @database

          @repositories.select { model?(it.entity_class) }.flat_map { repository_warnings(it) }
        end

        private

        def model?(entity_class) = entity_class.is_a?(Class) && entity_class < Boto::Model

        # A table that does not exist has no columns, so nothing is reported for it: the boot reports the missing table.
        def repository_warnings(repository)
          table = repository.__send__(:table_name)
          columns = @database.schema.columns(table).to_h { [it.name, it] }
          required_fields(repository.entity_class).filter_map do |field|
            format(MESSAGE, repository: repository.name, field:, table:, column: field) if columns[field]&.null
          end
        end

        def required_fields(entity_class)
          entity_class.field_definitions.select(&:required).map(&:name)
        end
      end
    end
  end
end
