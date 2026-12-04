# frozen_string_literal: true

# One row per minute and label combination. Labels that do not apply to the kind stay null, so the
# uniqueness is kept by the store inside a transaction (nulls never collide in a unique index).
Boto::Migration.define do
  create_table :boto_monitor_series, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.time :minute, null: false
    t.string :kind, size: 16, null: false
    t.string :verb, size: 16
    t.string :route, size: 512
    t.integer :status
    t.string :name, size: 512
    t.string :result, size: 64
    t.integer :count, null: false
    t.float :sum, null: false
    t.text :buckets, null: false
    t.index %i[service minute]
  end
end
