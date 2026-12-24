# frozen_string_literal: true

Boto::Migration.define do
  create_table :boto_job_steps, id: :bigint, timestamps: false do |t|
    t.bigint :instance_id, null: false
    t.integer :run, null: false
    t.string :name, null: false
    t.integer :position, null: false
    t.string :status, size: 16, null: false
    t.integer :read_count, null: false, default: 0
    t.integer :filtered_count, null: false, default: 0
    t.integer :skipped_count, null: false, default: 0
    t.integer :written_count, null: false, default: 0
    t.integer :retry_count, null: false, default: 0
    t.text :checkpoint
    t.bigint :started_at
    t.bigint :finished_at
    t.string :error_class
    t.string :error_code, size: 128
    t.string :error_location, size: 512
    t.index %i[instance_id run name], unique: true
  end
end
