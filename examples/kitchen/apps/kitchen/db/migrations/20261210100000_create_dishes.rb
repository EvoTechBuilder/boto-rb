# frozen_string_literal: true

Boto::Migration.define do
  create_table :dishes do |t|
    t.string :name, null: false, size: 120
    t.string :station, null: false, size: 16
    t.decimal :price, null: false, precision: 8, scale: 2
    t.integer :prep_minutes, null: false
  end
end
