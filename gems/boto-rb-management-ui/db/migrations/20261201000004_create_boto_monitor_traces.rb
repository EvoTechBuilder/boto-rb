# frozen_string_literal: true

Boto::Migration.define do
  create_table :boto_monitor_traces, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.string :trace_id, size: 32, null: false
    t.string :parent_id, size: 16
    t.time :received_at, null: false
    t.time :started_at, null: false
    t.string :verb, size: 16
    t.string :route, size: 512
    t.string :path, size: 512
    t.integer :status
    t.float :duration, null: false
    t.string :reason, size: 16, null: false
    t.text :spans, null: false
    t.index %i[service received_at]
  end
end
