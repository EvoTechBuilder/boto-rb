# frozen_string_literal: true

module Boto
  module Migration
    module Dsl
      # The `t` inside alter_table. Each call records one step, so rollback undoes them one by one.
      class AlterTable
        attr_reader :steps

        def initialize(name)
          @table = Identifier.check!(name)
          @steps = []
        end

        def add(name, type, **options)
          column = Identifier.check!(name)
          Database::TypeCatalog.check!(type, options)
          record("add #{@table}.#{column}",
                 ->(pool) { add_column(pool, column, type, options) },
                 ->(pool) { pool.ddl.drop_column(@table, column) })
        end

        def drop(name)
          column = Identifier.check!(name)
          record("drop #{@table}.#{column}", ->(pool) { pool.ddl.drop_column(@table, column) })
        end

        def rename(old_name, new_name)
          old_column = Identifier.check!(old_name)
          new_column = Identifier.check!(new_name)
          record("rename #{@table}.#{old_column}", ->(pool) { pool.ddl.rename_column(@table, old_column, new_column) })
        end

        def index(columns, unique: false)
          names = Array(columns).map { Identifier.check!(_1) }
          name = Identifier.index_name(@table, names)
          record("index #{name}",
                 ->(pool) { pool.ddl.add_index(@table, names, unique: unique, name: name) },
                 ->(pool) { pool.ddl.drop_index(@table, names, name: name) })
        end

        def native(name, sql)
          column = Identifier.check!(name)
          record("native #{@table}.#{column}", ->(pool) { pool.ddl.add_column(@table, column, sql) })
        end

        def references(name, **options)
          reference = Reference.new(name, **options)
          record("references #{@table}.#{reference.column}",
                 ->(pool) { add_reference(pool, reference) },
                 ->(pool) { pool.ddl.drop_column(@table, reference.column) })
        end

        private

        def record(description, up, down = nil)
          @steps << Plan::Step.new(description: description, up: up, down: down)
        end

        def add_column(pool, column, type, options)
          sql = Database::TypeCatalog.sql_type(type, pool.ddl.database_type, options)
          pool.ddl.add_column(@table, column, sql, **Database::TypeCatalog.column_options(options))
        end

        def add_reference(pool, reference)
          table = @table
          column = reference.column
          target = reference.table
          options = reference.foreign_key_options(pool)
          pool.ddl.alter_table(table) { add_foreign_key(column, target, **options) }
        end
      end
    end
  end
end
