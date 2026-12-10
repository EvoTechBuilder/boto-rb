# frozen_string_literal: true

Boto::Migration.define do
  create_table :columns do |t|
    t.string :name, null: false, size: 80
    t.integer :position, null: false
    t.references :board
  end
end
