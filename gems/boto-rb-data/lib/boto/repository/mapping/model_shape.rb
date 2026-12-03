# frozen_string_literal: true

module Boto
  class Repository
    module Mapping
      # Gives a model the shape of its table when the model declares neither id nor timestamps. Timestamps count when
      # either column is there, so a table with only one of them keeps them on the model and the schema check names
      # the missing one.
      module ModelShape
        ID_COLUMN = :id
        TIMESTAMP_COLUMNS = %i[created_at updated_at].freeze

        module_function

        def infer!(model, table, database)
          return if model.compiled? || !database.table_exists?(table)

          columns = database.schema(table).map(&:first)
          model.infer_shape!(id: columns.include?(ID_COLUMN), timestamps: columns.intersect?(TIMESTAMP_COLUMNS))
        end
      end
    end
  end
end
