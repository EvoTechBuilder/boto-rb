# frozen_string_literal: true

# The job counters of each service, minute, job and queue. Like the series, there is no unique index: two workers may
# insert the same key at once, and the queries sum the rows of a key.
Boto::Migration.define do
  create_table :boto_monitor_job_counts, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.time :minute, null: false
    t.string :job, size: 256, null: false
    t.string :queue, size: 64, null: false
    t.bigint :completed, null: false
    t.bigint :failed, null: false
    t.bigint :retried, null: false
    t.bigint :discarded, null: false
    t.float :duration_ms, null: false
    t.index %i[service minute job queue]
    t.index %i[minute]
  end
end
