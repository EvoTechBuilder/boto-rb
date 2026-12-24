# frozen_string_literal: true

module Boto
  module Migration
    # The schema_migrations table: one row per applied file. Its layout is the one earlier Boto versions wrote,
    # so a database migrated before this change reads the same.
    class Ledger
      TABLE = :schema_migrations
      COLUMN = :filename
      # Any bigint works; it only has to be the same in every process that migrates the same database.
      POSTGRES_LOCK_KEY = 4_815_162_342
      POSTGRES_LOCK_SQL = "SELECT pg_advisory_xact_lock(#{POSTGRES_LOCK_KEY})"

      # table: lets a tool keep its own ledger apart from the project's (the management-ui monitor does).
      def initialize(pool, table: TABLE)
        @pool = pool
        @table_name = table
        @table = pool.dialect.quote(table)
        @column = pool.dialect.quote(COLUMN)
        @create_sql = "CREATE TABLE IF NOT EXISTS #{@table} (#{@column} varchar(255) NOT NULL PRIMARY KEY)"
        @insert_sql = "INSERT INTO #{@table} (#{@column}) VALUES (#{pool.dialect.placeholder(1)})"
        @delete_sql = "DELETE FROM #{@table} WHERE #{@column} = #{pool.dialect.placeholder(1)}"
      end

      # Reads without creating the table: a database that was never migrated has nothing applied.
      def applied
        return [] unless table?

        @pool.select("SELECT #{@column} FROM #{@table} ORDER BY #{@column}").map(&:first)
      end

      # Call first inside the migrator's transaction. Postgres serializes the migrators with the advisory lock; SQLite
      # has none, so two migrators race on their writes and the loser fails there instead of applying a file twice.
      def prepare
        @pool.select(POSTGRES_LOCK_SQL) if @pool.dialect.name == :postgres
        # PostgreSQL prints a NOTICE when IF NOT EXISTS finds the table, and it would reach the log at every boot.
        @pool.execute(@create_sql) unless table?
      end

      def record(name)
        @pool.execute(@insert_sql, [name])
      end

      def forget(name)
        @pool.execute(@delete_sql, [name])
      end

      private

      def table? = @pool.schema.tables.include?(@table_name)
    end
  end
end
