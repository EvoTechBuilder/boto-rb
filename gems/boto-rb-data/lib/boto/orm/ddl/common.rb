# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # The SQL both databases share. A generator turns definitions into statement strings and never runs them.
      module Common
        NOT_NULL = "NOT NULL"
        PRIMARY_KEY = "PRIMARY KEY"
        UNIQUE = "UNIQUE"
        DEFAULT = "DEFAULT"
        REFERENCED_COLUMN = "id"
        ON_DELETE = { restrict: "RESTRICT", cascade: "CASCADE", set_null: "SET NULL" }.freeze
        CREATE_INDEX = "CREATE INDEX"
        CREATE_UNIQUE_INDEX = "CREATE UNIQUE INDEX"

        def initialize(dialect)
          @dialect = dialect
        end

        def create_table(table)
          indexes = table.indexes + column_indexes(table.name, table.columns)
          [create_table_sql(table), *indexes.map { index_sql(it) }]
        end

        def drop_table(name)
          ["DROP TABLE #{quote(name)}"]
        end

        def add_column(table, column)
          [alter_table_sql(table, "ADD COLUMN #{column_sql(column)}"),
           *column_indexes(table, [column]).map { index_sql(it) }]
        end

        # PostgreSQL drops a column's indexes with it; SQLite overrides this and drops them first.
        def drop_column(table, column, _indexes)
          [alter_table_sql(table, "DROP COLUMN #{quote(column)}")]
        end

        def rename_column(table, old_name, new_name)
          [alter_table_sql(table, "RENAME COLUMN #{quote(old_name)} TO #{quote(new_name)}")]
        end

        def add_index(index)
          [index_sql(index)]
        end

        def drop_index(name)
          ["DROP INDEX #{quote(name)}"]
        end

        def add_foreign_key(table, column, foreign_key)
          [alter_table_sql(table, "ADD COLUMN #{column_sql(column)} #{references_sql(foreign_key)}")]
        end

        private

        def quote(name)
          @dialect.quote(name)
        end

        def alter_table_sql(table, clause)
          "ALTER TABLE #{quote(table)} #{clause}"
        end

        def create_table_sql(table)
          definitions = table.columns.map { column_sql(it) }
          definitions << "#{PRIMARY_KEY} (#{column_list(table.composite_key)})" if table.composite_key
          definitions.concat(table.foreign_keys.map { "FOREIGN KEY (#{quote(it.column)}) #{references_sql(it)}" })
          "CREATE TABLE #{quote(table.name)} (#{definitions.join(', ')})"
        end

        def column_sql(column)
          definition = "#{quote(column.name)} #{column.sql_type}"
          return "#{definition} #{self.class::IDENTITY_SUFFIX}" if column.identity

          [definition, *constraints(column)].join(" ")
        end

        def constraints(column)
          parts = []
          parts << NOT_NULL unless column.null && !column.primary_key
          parts << PRIMARY_KEY if column.primary_key
          parts << "#{DEFAULT} #{literal(column.default)}" unless column.default.equal?(ColumnDef::NO_DEFAULT)
          parts << UNIQUE if column.unique
          parts
        end

        def literal(value)
          Literal.sql(value, booleans: self.class::BOOLEANS)
        end

        def references_sql(foreign_key)
          parts = ["REFERENCES #{quote(foreign_key.target)} (#{quote(REFERENCED_COLUMN)})"]
          parts << on_delete_sql(foreign_key.on_delete) if foreign_key.on_delete
          parts.join(" ")
        end

        def on_delete_sql(action)
          sql = ON_DELETE.fetch(action) do
            raise ArgumentError, "on_delete must be one of: #{ON_DELETE.keys.join(', ')}, got #{action.inspect}"
          end
          "ON DELETE #{sql}"
        end

        def index_sql(index)
          kind = index.unique ? CREATE_UNIQUE_INDEX : CREATE_INDEX
          "#{kind} #{quote(index.name)} ON #{quote(index.table)} (#{column_list(index.columns)})"
        end

        def column_indexes(table, columns)
          columns.select(&:index).map { IndexDef.for_column(table, it.name) }
        end

        def column_list(names)
          names.map { quote(it) }.join(", ")
        end
      end
    end
  end
end
