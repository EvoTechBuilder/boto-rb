# frozen_string_literal: true

Boto::Migration.define do
  create_table :boards do |t|
    t.string :name, null: false, size: 120
  end
end
