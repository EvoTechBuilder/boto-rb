# frozen_string_literal: true

module Boto
  module Migration
    # The `t` inside create_table: Sequel's generator with the Boto types.
    class TableWriter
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
        primary_key(id_type)
        yield self if block_given?
        %i[created_at updated_at].each { time(_1, null: false) } if timestamps
      end

      def column(type, name, **options)
        sql = Database::TypeCatalog.sql_type(type, @adapter, options)
        @generator.column(Identifier.check!(name), sql, Database::TypeCatalog.column_options(options))
      end

      def native(name, sql)
        @generator.column(Identifier.check!(name), sql)
      end

      def references(name, **options)
        reference = Reference.new(name, **options)
        @generator.foreign_key(reference.column, reference.table, reference.foreign_key_options(@db))
      end

      def index(columns, unique: false)
        names = Array(columns).map { Identifier.check!(_1) }
        @generator.index(names, unique: unique, name: Identifier.index_name(@table, names))
      end

      private

      def primary_key(id_type)
        return @generator.primary_key(:id) if id_type == :integer

        @generator.column(:id, Database::TypeCatalog.sql_type(:uuid, @adapter), primary_key: true)
      end
    end
  end
end
