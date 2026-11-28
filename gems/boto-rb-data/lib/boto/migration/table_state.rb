# frozen_string_literal: true

module Boto
  module Migration
    # What a plan knows about the tables: the database as it is, changed by the migrations recorded before.
    class TableState
      PRIMARY_KEY = :id
      TIMESTAMPS = %i[created_at updated_at].freeze

      def initialize(db)
        @db = db
        @tables = {}
        @dropped = []
        @unknown = false
      end

      # A pending Sequel.migration can change tables this plan cannot see, so the database state is no longer trusted.
      def unknown!
        @unknown = true
      end

      def create(table, id_type:, timestamps:)
        columns = timestamps ? [PRIMARY_KEY, *TIMESTAMPS] : [PRIMARY_KEY]
        @dropped.delete(table)
        @tables[table] = { columns: columns, primary: { db_type: Database::TypeCatalog.sql_type(id_type, @db.database_type) } }
      end

      def drop(table)
        @tables.delete(table)
        @dropped << table
      end

      def exists?(table)
        return true if @tables.key?(table)
        return false if @dropped.include?(table)

        @unknown || @db.table_exists?(table)
      end

      # Unknown columns count as present; the table check reports a table that is really missing.
      def column?(table, column)
        state = known(table)
        state.nil? || state[:columns].include?(column)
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

      def known(table)
        return @tables[table] if @tables.key?(table)
        return if @unknown || @dropped.include?(table) || !@db.table_exists?(table)

        @tables[table] = load_from_db(table)
      end

      def load_from_db(table)
        entries = @db.schema(table, reload: true)
        { columns: entries.map(&:first), primary: entries.find { |_name, info| info[:primary_key] }&.last }
      end
    end
  end
end
