# frozen_string_literal: true

# Helpers for the Postgres runs: they only happen when BOTO_MONITOR_TEST_POSTGRES_URL is set.
module MonitorDatabase
  TABLES = %i[boto_monitor_instances boto_monitor_series boto_monitor_errors boto_monitor_n_plus_ones
              boto_monitor_traces boto_monitor_runtime boto_monitor_streams boto_monitor_jobs boto_monitor_job_counts
              boto_monitor_job_slots boto_monitor_job_actions
              boto_monitor_schema_migrations].freeze

  module_function

  def postgres_url
    ENV.fetch("BOTO_MONITOR_TEST_POSTGRES_URL", nil)
  end

  # Starts each Postgres test from an empty database, so the migrations really run.
  def reset(database)
    existing = database.schema.tables
    TABLES.each { |table| database.ddl.drop_table(table) if existing.include?(table) }
  end

  # Fixtures go in through the same statements the store writes with.
  def insert(database, table, row)
    Boto::ManagementUi::Monitor::SqlStore::Statements.new(database).insert(table, row)
  end
end
