# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # SQLite statements. Changing a foreign key needs the table rebuild, which is not written yet.
      class Sqlite
        include Common

        IDENTITY_SUFFIX = "NOT NULL PRIMARY KEY AUTOINCREMENT"
        BOOLEANS = { true => "1", false => "0" }.freeze
        ADD_FOREIGN_KEY_MESSAGE = "add_foreign_key on SQLite needs the table rebuild (task 9b)"

        # ADD COLUMN cannot carry UNIQUE on SQLite, so the constraint becomes a unique index.
        def add_column(table, column)
          return super unless column.unique

          super(table, column.with(unique: false)) + [index_sql(IndexDef.key_for_column(table, column.name))]
        end

        # SQLite refuses to drop a column that an index uses, so those indexes go first.
        def drop_column(table, column, indexes)
          holding = indexes.select { _1.columns.include?(column.to_sym) }
          holding.flat_map { drop_index(_1.name) } + super
        end

        def add_foreign_key(_table, _column, _foreign_key)
          raise NotImplementedError, ADD_FOREIGN_KEY_MESSAGE
        end
      end
    end
  end
end
