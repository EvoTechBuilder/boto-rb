# frozen_string_literal: true

# Last runtime of each instance in each minute; a batch in the same minute overwrites the row.
Boto::Migration.define do
  create_table :boto_monitor_runtime, timestamps: false do |t|
    t.string :service, size: 128, null: false
    t.string :instance, size: 128, null: false
    t.integer :process, null: false
    t.time :minute, null: false
    t.float :cpu
    t.bigint :memory
    t.bigint :memory_limit
    t.float :cpu_limit
    t.string :memory_source, size: 64
    t.bigint :gc_count
    t.integer :pool_size
    t.integer :pool_in_use
    t.integer :in_flight
    t.bigint :dropped
    t.index %i[service minute]
    t.index %i[service instance process minute], unique: true
  end
end
