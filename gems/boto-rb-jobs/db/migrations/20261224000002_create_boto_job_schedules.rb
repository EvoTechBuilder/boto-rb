# frozen_string_literal: true

Boto::Migration.define do
  create_table :boto_job_schedules, timestamps: false do |t|
    t.string :job, null: false
    t.string :expression, null: false
    t.bigint :last_slot
    t.bigint :created_at, null: false
    t.index [:job], unique: true
  end
end
