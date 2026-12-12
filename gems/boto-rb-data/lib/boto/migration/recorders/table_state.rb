# frozen_string_literal: true

module Boto
  module Migration
    module Recorders
      # What a plan knows about the tables: the database as it is, changed by the migrations recorded before.
      class TableState
        PRIMARY_KEY = :id
        TIMESTAMPS = %i[created_at updated_at].freeze

        def initialize(pool)
          @pool = pool
          @tables = {}
          @dropped = []
          @unknown = false
        end

        # A pending migration can change tables this plan cannot see, so the database state is no longer trusted.
        def unknown!
          @unknown = true
        end

        # id_type is nil for a table without id.
        def create(table, id_type:, timestamps:)
          columns = [*(PRIMARY_KEY if id_type), *(TIMESTAMPS if timestamps)]
          primary = id_type && primary_column(id_type)
          @dropped.delete(table)
          @tables[table] = { columns: columns, primary: primary }
        end

        def drop(table)
          @tables.delete(table)
          @dropped << table
        end

        def exists?(table)
          return true if @tables.key?(table)
          return false if @dropped.include?(table)

          @unknown || table_exists?(table)
        end

        # Unknown columns count as present; the table check reports a table that is really missing.
        def column?(table, column)
          state = known(table)
          state.nil? || state[:columns].include?(column)
        end

        # Only a known table without id answers false; an unknown table is not reported here.
        def id?(table)
          state = known(table)
          state.nil? || state[:columns].include?(PRIMARY_KEY)
        end

        def primary_key_matches?(table, type)
          primary = known(table)&.fetch(:primary)
          primary.nil? || Database::TypeCatalog.compatible?(type, primary)
        end

        def add_column(table, column)
          known(table)&.fetch(:columns)&.push(column)
        end

        def drop_column(table, column)
          known(table)&.fetch(:columns)&.delete(column)
        end

        def rename_column(table, old_column, new_column)
          drop_column(table, old_column)
          add_column(table, new_column)
        end

        private

        # The id a create_table makes, as the database would report it (a Boto::Orm::Column).
        def primary_column(id_type)
          db_type = Database::TypeCatalog.sql_type(id_type, @pool.ddl.database_type).downcase
          Orm::Column.new(name: PRIMARY_KEY, type: Orm::ColumnType.for(db_type), db_type: db_type,
                          null: false, default: nil, primary_key: true)
        end

        def table_exists?(table)
          @pool.schema.tables.include?(table)
        end

        def known(table)
          return @tables[table] if @tables.key?(table)
          return if @unknown || @dropped.include?(table) || !table_exists?(table)

          @tables[table] = load_from_db(table)
        end

        def load_from_db(table)
          columns = @pool.schema.columns(table)
          { columns: columns.map(&:name), primary: columns.find(&:primary_key) }
        end
      end
    end
  end
end
