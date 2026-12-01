# frozen_string_literal: true

Boto::Migration.define do
  create_table :boto_monitor_instances, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.string :instance, size: 128, null: false
    t.integer :process, null: false
    t.string :boto_version, size: 32, null: false
    t.time :started_at, null: false
    t.time :last_seen_at, null: false
    t.integer :in_flight, null: false
    t.index %i[service instance process], unique: true
  end
end
