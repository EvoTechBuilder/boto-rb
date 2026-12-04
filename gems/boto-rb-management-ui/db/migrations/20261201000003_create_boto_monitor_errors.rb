# frozen_string_literal: true

Boto::Migration.define do
  create_table :boto_monitor_errors, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.string :fingerprint, size: 600, null: false
    t.string :class_name, size: 256
    t.string :message, size: 1000
    t.string :location, size: 512
    t.string :verb, size: 16
    t.string :route, size: 512
    t.integer :count, null: false
    t.time :first_at, null: false
    t.time :last_at, null: false
    t.text :backtrace, null: false
    t.string :trace_id, size: 32
    t.index %i[service fingerprint], unique: true
  end
end
