# frozen_string_literal: true

# Every time is a bigint of seconds since 1970, written from the database clock (Boto::Jobs::DatabaseClock).
Boto::Migration.define do
  create_table :boto_jobs, id: :bigint, timestamps: false do |t|
    t.string :job, null: false
    t.string :queue, size: 64, null: false
    t.integer :priority, null: false, default: 0
    t.text :params, null: false
    t.string :status, size: 16, null: false
    t.integer :attempts, null: false, default: 0
    t.integer :deaths, null: false, default: 0
    t.boolean :again, null: false, default: false
    t.bigint :run_at, null: false
    t.bigint :created_at, null: false
    t.bigint :started_at
    t.bigint :heartbeat_at
    t.bigint :finished_at
    t.string :owner, size: 64
    t.bigint :scheduled_for
    t.bigint :instance_id
    t.string :error_class
    t.string :error_code, size: 128
    t.string :error_location, size: 512
    t.index %i[job scheduled_for], unique: true
    t.index %i[status finished_at]
  end

  # Partial indexes: the sweeps only read queued jobs (the workers' pick) and running ones (the heartbeat check).
  execute "CREATE INDEX boto_jobs_queued_idx ON boto_jobs (queue, priority, run_at, id) WHERE status = 'queued'"
  execute "CREATE INDEX boto_jobs_running_idx ON boto_jobs (heartbeat_at) WHERE status = 'running'"
  # The panel's list of the next scheduled jobs: ordered by run_at, which the queued index above cannot serve.
  execute "CREATE INDEX boto_jobs_scheduled_idx ON boto_jobs (run_at) WHERE status = 'queued'"

  down do
    execute "DROP TABLE boto_jobs"
  end
end
