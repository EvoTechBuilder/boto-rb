# frozen_string_literal: true

# The streams open in each process: the last batch of the process wins, and the panel sums the live processes.
Boto::Migration.define do
  alter_table :boto_monitor_instances do |t|
    t.add :streams_open, :integer
  end

  down do
    execute "ALTER TABLE boto_monitor_instances DROP COLUMN streams_open"
  end
end
