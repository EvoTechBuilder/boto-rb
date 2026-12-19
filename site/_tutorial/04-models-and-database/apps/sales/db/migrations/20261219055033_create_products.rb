# frozen_string_literal: true

Boto::Migration.define do
  create_table :products do |t|
    t.string :name, null: false, size: 120
    t.decimal :price, null: false, precision: 10, scale: 2
  end
end
