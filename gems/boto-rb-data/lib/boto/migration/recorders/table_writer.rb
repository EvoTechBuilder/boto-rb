# frozen_string_literal: true

module Boto
  module Migration
    module Recorders
      # The `t` inside create_table: Sequel's generator with the Boto types.
      class TableWriter
        ID_PRIMARY_KEY_MESSAGE = "primary_key needs id: false, a table with id uses id as its primary key"

        Database::TypeCatalog::SQL.each_key do |type|
          define_method(type) { |name, **options| column(type, name, **options) }
        end

        def initialize(generator, db, table)
          @generator = generator
          @adapter = db.database_type
          @db = db
          @table = table
        end

        # Called from inside the Sequel generator block; the id and timestamps come from the migration.
        def build(id_type, timestamps)
          @with_id = !id_type.nil?
          add_id(id_type) if @with_id
          yield self if block_given?
          %i[created_at updated_at].each { time(_1, null: false) } if timestamps
        end

        # Composite key of a table without id; the columns must already be declared in this block.
        def primary_key(columns)
          raise ArgumentError, ID_PRIMARY_KEY_MESSAGE if @with_id

          names = Array(columns).map { Dsl::Identifier.check!(_1) }
          missing = names - @generator.columns.map { _1[:name] }
          raise ArgumentError, "primary_key uses columns not declared before it: #{missing.join(", ")}" if missing.any?

          @generator.primary_key(names)
        end

        def column(type, name, **options)
          sql = Database::TypeCatalog.sql_type(type, @adapter, options)
          @generator.column(Dsl::Identifier.check!(name), sql, Database::TypeCatalog.column_options(options))
        end

        def native(name, sql)
          @generator.column(Dsl::Identifier.check!(name), sql)
        end

        def references(name, **options)
          reference = Dsl::Reference.new(name, **options)
          @generator.foreign_key(reference.column, reference.table, reference.foreign_key_options(@db))
        end

        def index(columns, unique: false)
          names = Array(columns).map { Dsl::Identifier.check!(_1) }
          @generator.index(names, unique: unique, name: Dsl::Identifier.index_name(@table, names))
        end

        private

        def add_id(id_type)
          return @generator.primary_key(:id) if id_type == :integer

          @generator.column(:id, Database::TypeCatalog.sql_type(:uuid, @adapter), primary_key: true)
        end
      end
    end
  end
end
