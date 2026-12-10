# frozen_string_literal: true

Boto::Migration.define do
  create_table :orders do |t|
    t.integer :table_number, null: false
    t.string :code, null: false, size: 8
    t.string :status, null: false, size: 16
    t.index :code, unique: true
  end
end
