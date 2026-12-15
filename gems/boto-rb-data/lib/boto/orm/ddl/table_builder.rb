# frozen_string_literal: true

module Boto
  module Orm
    class Ddl
      # The `t` of create_table: it records the declarations, and the generator writes the SQL later.
      class TableBuilder
        IDENTITY_TYPE = "integer"

        # A block with one parameter gets the builder; any other block runs inside it, as Sequel's does.
        def self.build(name, &block)
          builder = new(name)
          return builder.to_table unless block

          block.arity == 1 ? block.call(builder) : builder.instance_exec(&block)
          builder.to_table
        end

        def initialize(name)
          @name = name.to_sym
          @columns = []
          @composite_key = nil
          @foreign_keys = []
          @indexes = []
        end

        # The names declared so far, in order; the key of a composite primary key must be one of them.
        def columns
          @columns.map(&:name)
        end

        def primary_key(key)
          return composite_primary_key(key) if key.is_a?(Array)

          @columns << ColumnDef.build(key, IDENTITY_TYPE, identity: true)
        end

        def column(name, sql_type, **options)
          @columns << ColumnDef.build(name, sql_type, **options)
        end

        def foreign_key(column, target, type:, null: true, on_delete: nil)
          @columns << ColumnDef.build(column, type, null: null)
          @foreign_keys << ForeignKeyDef.new(column: column.to_sym, target: target.to_sym, on_delete: on_delete)
        end

        def index(columns, name:, unique: false)
          @indexes << IndexDef.new(table: @name, name: name, columns: Array(columns).map(&:to_sym), unique: unique)
        end

        def to_table
          TableDef.new(name: @name, columns: @columns, composite_key: @composite_key,
                       foreign_keys: @foreign_keys, indexes: @indexes)
        end

        private

        # A composite key makes its columns NOT NULL, as SQLite allows NULL in a key otherwise.
        def composite_primary_key(names)
          names = names.map(&:to_sym)
          missing = names - columns
          raise ArgumentError, "primary_key uses columns not declared before it: #{missing.join(", ")}" if missing.any?

          @composite_key = names
          @columns.map! { names.include?(_1.name) ? _1.with(null: false) : _1 }
        end
      end
    end
  end
end
