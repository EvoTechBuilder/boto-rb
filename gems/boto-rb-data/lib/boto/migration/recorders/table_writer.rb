# frozen_string_literal: true

module Boto
  module Migration
    module Recorders
      # The `t` inside create_table: the Orm's table builder with the Boto types.
      class TableWriter
        ID_PRIMARY_KEY_MESSAGE = "primary_key needs id: false, a table with id uses id as its primary key"

        Database::TypeCatalog::SQL.each_key do |type|
          define_method(type) { |name, **options| column(type, name, **options) }
        end

        def initialize(generator, pool, table)
          @generator = generator
          @adapter = pool.ddl.database_type
          @pool = pool
          @table = table
        end

        # Called from inside the Orm's table block; the id and timestamps come from the migration.
        def build(id_type, timestamps)
          @with_id = !id_type.nil?
          add_id(id_type) if @with_id
          yield self if block_given?
          %i[created_at updated_at].each { time(it, null: false) } if timestamps
        end

        # Composite key of a table without id; the columns must already be declared in this block.
        def primary_key(columns)
          raise ArgumentError, ID_PRIMARY_KEY_MESSAGE if @with_id

          names = Array(columns).map { Dsl::Identifier.check!(it) }
          missing = names - @generator.columns
          raise ArgumentError, "primary_key uses columns not declared before it: #{missing.join(', ')}" if missing.any?

          @generator.primary_key(names)
        end

        def column(type, name, **options)
          sql = Database::TypeCatalog.sql_type(type, @adapter, options)
          @generator.column(Dsl::Identifier.check!(name), sql, **Database::TypeCatalog.column_options(options))
        end

        def native(name, sql)
          @generator.column(Dsl::Identifier.check!(name), sql)
        end

        def references(name, **)
          reference = Dsl::Reference.new(name, **)
          @generator.foreign_key(reference.column, reference.table, **reference.foreign_key_options(@pool))
        end

        def index(columns, unique: false)
          names = Array(columns).map { Dsl::Identifier.check!(it) }
          @generator.index(names, unique: unique, name: Dsl::Identifier.index_name(@table, names))
        end

        private

        def add_id(id_type)
          sql_type = Database::TypeCatalog.sql_type(id_type, @adapter)
          return @generator.column(:id, sql_type, primary_key: true) if id_type == :uuid

          @generator.primary_key(:id, type: sql_type)
        end
      end
    end
  end
end
