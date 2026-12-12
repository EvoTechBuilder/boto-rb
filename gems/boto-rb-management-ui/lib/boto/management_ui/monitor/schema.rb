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

        def self.apply(database, migrations_dir: MIGRATIONS_DIR)
          ledger = Boto::Migration::Ledger.new(database, table: CONTROL_TABLE)
          Boto::Database::Migrator.new(database, migrations_dir, ids: IDS, ledger: ledger).migrate
          nil
        end
      end
    end
  end
end
