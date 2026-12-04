# frozen_string_literal: true

# Browser data: the series of pages and browser calls get their labels, and the browser errors share the errors
# table with source "browser". The unique index now has the source, so a server and a browser error with the same
# fingerprint stay apart. Existing rows get source "server".
Boto::Migration.define do
  execute "DROP INDEX boto_monitor_errors_service_fingerprint_index"

  alter_table :boto_monitor_series do |t|
    t.add :metric, :string, size: 16
    t.add :ref, :string, size: 128
    t.add :operation, :string, size: 512
  end

  alter_table :boto_monitor_errors do |t|
    t.add :source, :string, size: 16, null: false, default: "server"
    t.add :browsers, :text
    t.index %i[service source fingerprint], unique: true
  end

  down do
    execute "DROP INDEX boto_monitor_errors_service_source_fingerprint_index"
    execute "CREATE UNIQUE INDEX boto_monitor_errors_service_fingerprint_index " \
            "ON boto_monitor_errors (service, fingerprint)"
    execute "ALTER TABLE boto_monitor_errors DROP COLUMN browsers"
    execute "ALTER TABLE boto_monitor_errors DROP COLUMN source"
    execute "ALTER TABLE boto_monitor_series DROP COLUMN operation"
    execute "ALTER TABLE boto_monitor_series DROP COLUMN ref"
    execute "ALTER TABLE boto_monitor_series DROP COLUMN metric"
  end
end
