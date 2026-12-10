# frozen_string_literal: true

Boto::Migration.define do
  create_table :cards do |t|
    t.references :board
    t.references :column
    t.string :title, null: false, size: 200
    t.text :description
    t.integer :position, null: false
  end
end
