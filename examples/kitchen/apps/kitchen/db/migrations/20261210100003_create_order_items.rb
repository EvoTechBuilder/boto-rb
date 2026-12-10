# frozen_string_literal: true

Boto::Migration.define do
  create_table :order_items do |t|
    t.references :order, null: false
    t.references :dish, to: :dishes, null: false
    t.integer :quantity, null: false
    t.decimal :unit_price, null: false, precision: 8, scale: 2
  end
end
