# frozen_string_literal: true

# The slots of each process of an instance, one row per queue. The process's last batch replaces its rows, and the
# panel sums the processes seen recently. The process is the pid, so the web and jobs processes of one machine differ.
Boto::Migration.define do
  create_table :boto_monitor_job_slots, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.string :instance, size: 128, null: false
    t.bigint :process, null: false
    t.string :queue, size: 64, null: false
    t.bigint :slots, null: false
    t.bigint :busy, null: false
    t.time :last_seen_at, null: false
    t.index %i[service instance process]
    t.index %i[service last_seen_at]
    t.index %i[last_seen_at]
  end
end
