# frozen_string_literal: true

module Boto
  module Orm
    # The DDL of one pool. Each method generates its statements first, so a bad argument raises before any SQL
    # runs, and then runs them in one transaction. Migrations run at boot, so clear code matters more than allocations.
    class Ddl
      GENERATORS = { sqlite: Sqlite, postgres: Postgres }.freeze

      def initialize(pool)
        @pool = pool
        @generator = GENERATORS.fetch(pool.dialect.name).new(pool.dialect)
      end

      def database_type
        @pool.dialect.name
      end

      def create_table(name, &)
        run(@generator.create_table(TableBuilder.build(name, &)))
      end

      def drop_table(name)
        run(@generator.drop_table(name))
      end

      def add_column(table, column, sql_type, **)
        run(@generator.add_column(table, ColumnDef.build(column, sql_type, **)))
      end

      # SQLite needs the indexes of the column to drop them first, so they are read here.
      def drop_column(table, column)
        return run(@generator.drop_column(table, column, @pool.schema.indexes(table))) unless rebuild_drop?(table,
                                                                                                            column)

        rebuild(table) { |definition| definition.with(columns: definition.columns.reject { it.name == column.to_sym }) }
      end

      def rename_column(table, old_name, new_name)
        run(@generator.rename_column(table, old_name, new_name))
      end

      def add_index(table, columns, name:, unique: false)
        run(@generator.add_index(IndexDef.new(table: table, name: name, columns: Array(columns), unique: unique)))
      end

      # The table and the columns are only there for the call shape of Sequel's: the name identifies the index.
      def drop_index(_table, _columns, name:)
        run(@generator.drop_index(name))
      end

      def add_foreign_key(table, column, target, type:, null: true, on_delete: nil)
        column_def = ColumnDef.build(column, type, null: null)
        foreign_key = ForeignKeyDef.new(column: column.to_sym, target: target.to_sym, on_delete: on_delete)
        return run(@generator.add_foreign_key(table, column_def, foreign_key)) unless database_type == :sqlite

        rebuild(table) do |definition|
          definition.with(columns: [*definition.columns, column_def],
                          foreign_keys: [*definition.foreign_keys, foreign_key])
        end
      end

      def alter_table(table, &)
        AlterTable.new(self, table).instance_exec(&)
      end

      def execute(sql)
        @pool.execute(sql)
      end

      private

      def run(statements)
        @pool.transaction { statements.each { @pool.execute(it) } }
      end

      # The rebuild opens its own transaction, so it cannot run inside run's.
      def rebuild(table, &)
        SqliteRebuild.new(@pool, table).call(&)
      end

      def rebuild_drop?(table, column)
        return false unless database_type == :sqlite

        SqliteRebuild::Definition.constrained?(SqliteRebuild::Definition.read(@pool, table), column.to_sym)
      end
    end
  end
end
