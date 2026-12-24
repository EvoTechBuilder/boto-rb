# frozen_string_literal: true

# The retry and delete requests of the panel, one row per request. open_slot is 1 while the request is open (pending or
# sent) and NULL once it is closed: the unique index then allows one open request per job, and NULLs never clash, so two
# clicks at once keep one row. Requests are delivered in the ingest reply and closed by the result the project sends.
Boto::Migration.define do
  create_table :boto_monitor_job_actions, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.bigint :job_id, null: false
    t.string :action, size: 16, null: false
    t.string :requested_by, size: 128, null: false
    t.string :status, size: 16, null: false
    t.bigint :open_slot, null: true
    t.time :created_at, null: false
    t.time :sent_at, null: true
    t.time :finished_at, null: true
    t.index %i[service job_id open_slot], unique: true
    t.index %i[service status]
    t.index %i[created_at]
  end
end
