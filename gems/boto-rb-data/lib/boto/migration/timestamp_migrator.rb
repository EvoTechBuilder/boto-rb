# frozen_string_literal: true

module Boto
  module Migration
    # Sequel's timestamp migrator, which also hands every Boto migration the project's ids.
    class TimestampMigrator < Sequel::TimestampMigrator
      def initialize(db, directory, opts = {}, ids: DEFAULT_IDS)
        @ids = ids
        super(db, directory, opts)
      end

      private

      def load_migration_file(file)
        migration = super
        migration.is_a?(Dsl::Definition) ? migration.bind(@ids) : migration
      end
    end
  end
end
