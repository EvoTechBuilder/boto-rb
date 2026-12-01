# frozen_string_literal: true

Boto::Migration.define do
  create_table :boto_monitor_n_plus_ones, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.string :fingerprint, size: 1530, null: false
    t.string :verb, size: 16
    t.string :route, size: 512
    t.text :sql, null: false
    t.integer :count, null: false
    t.integer :max_repeats, null: false
    t.time :first_at, null: false
    t.time :last_at, null: false
    t.string :trace_id, size: 32
    t.index %i[service fingerprint], unique: true
  end
end
