# frozen_string_literal: true

Boto::Migration.define do
  create_table :doctors, timestamps: false do |t|
    t.string :name, null: false, size: 120
    t.references :specialty
    t.decimal :price, null: false, precision: 8, scale: 2
    t.integer :slot_minutes, null: false
    t.integer :work_start, null: false
    t.integer :work_end, null: false
  end
end
