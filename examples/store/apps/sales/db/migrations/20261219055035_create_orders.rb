# frozen_string_literal: true

Boto::Migration.define do
  create_table :orders do |t|
    t.references :product
    t.integer :quantity, null: false
  end
end
