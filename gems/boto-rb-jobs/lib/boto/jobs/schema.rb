# frozen_string_literal: true

require "boto/database"

module Boto
  module Jobs
    # Applies this gem's db/migrations to the project's database, in a control table of its own, so they never mix
    # with the project's migrations.
    class Schema
      MIGRATIONS_DIR = File.expand_path("../../../db/migrations", __dir__)
      CONTROL_TABLE = :boto_job_schema_migrations
      IDS = :integer

      def self.apply(pool, migrations_dir: MIGRATIONS_DIR)
        ledger = Boto::Migration::Ledger.new(pool, table: CONTROL_TABLE)
        Boto::Database::Migrator.new(pool, migrations_dir, ids: IDS, ledger: ledger).migrate
        nil
      end
    end
  end
end
