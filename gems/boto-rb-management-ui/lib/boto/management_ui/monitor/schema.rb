# frozen_string_literal: true

require "boto/database"

module Boto
  module ManagementUi
    module Monitor
      # Applies this gem's db/migrations to the monitor database, in a control table of its own, so they never mix
      # with the migrations of a project that shares the database.
      class Schema
        MIGRATIONS_DIR = File.expand_path("../../../../db/migrations", __dir__)
        CONTROL_TABLE = :boto_monitor_schema_migrations
        IDS = :integer
        # "boto" in ASCII: a fixed key for the Postgres advisory lock, unlikely to clash with an app's own lock.
        ADVISORY_LOCK_KEY = 1_651_996_272

        def self.apply(database, migrations_dir: MIGRATIONS_DIR)
          new(database, migrations_dir: migrations_dir).apply
        end

        def initialize(database, migrations_dir: MIGRATIONS_DIR)
          @database = database
          @migrations_dir = migrations_dir
        end

        def apply
          with_lock do
            pending = pending_names
            Migration::Plan.new(@database, @migrations_dir, ids: IDS).check_migrate!(pending)
            Migration::TimestampMigrator.new(@database, @migrations_dir, { table: CONTROL_TABLE }, ids: IDS).run
          end
          nil
        end

        private

        # Gateway workers (--processes) and replicas start together. SQLite: the first worker holds the write lock
        # while it migrates and the others wait for it; Postgres: an advisory lock.
        def with_lock(&block)
          return @database.transaction(mode: :immediate, &block) if @database.database_type == :sqlite
          return yield unless @database.database_type == :postgres

          @database.synchronize do
            @database.run("SELECT pg_advisory_lock(#{ADVISORY_LOCK_KEY})")
            begin
              yield
            ensure
              @database.run("SELECT pg_advisory_unlock(#{ADVISORY_LOCK_KEY})")
            end
          end
        end

        def pending_names
          applied = @database.table_exists?(CONTROL_TABLE) ? @database[CONTROL_TABLE].select_map(:filename) : []
          file_names - applied
        end

        def file_names
          Dir.glob("*.rb", base: @migrations_dir).sort
        end
      end
    end
  end
end
