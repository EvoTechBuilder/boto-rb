# frozen_string_literal: true

Boto::Migration.define do
  create_table :boto_job_instances, id: :bigint, timestamps: false do |t|
    t.string :job, null: false
    t.string :params_digest, size: 64, null: false
    t.text :params, null: false
    t.integer :run, null: false, default: 1
    t.string :status, size: 16, null: false
    t.bigint :job_id
    t.bigint :created_at, null: false
    t.bigint :finished_at
    t.index %i[job params_digest], unique: true
    # The panel reads the batches by status, newest first.
    t.index %i[status finished_at]
  end
end
