# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # SQLite statements. Adding a foreign key or dropping a key column is not ALTER TABLE here: SqliteRebuild builds
      # the table again, with the statements below.
      class Sqlite
        include Common

        IDENTITY_SUFFIX = "NOT NULL PRIMARY KEY AUTOINCREMENT"
        BOOLEANS = { true => "1", false => "0" }.freeze

        # ADD COLUMN cannot carry UNIQUE on SQLite, so the constraint becomes a unique index.
        def add_column(table, column)
          return super unless column.unique

          super(table, column.with(unique: false)) + [index_sql(IndexDef.key_for_column(table, column.name))]
        end

        # SQLite refuses to drop a column that an index uses, so those indexes go first.
        def drop_column(table, column, indexes)
          holding = indexes.select { it.columns.include?(column.to_sym) }
          holding.flat_map { drop_index(it.name) } + super
        end

        def rename_table(from, to)
          ["ALTER TABLE #{quote(from)} RENAME TO #{quote(to)}"]
        end

        def copy_rows(from, to, columns)
          list = column_list(columns)
          ["INSERT INTO #{quote(to)} (#{list}) SELECT #{list} FROM #{quote(from)}"]
        end
      end
    end
  end
end
