# frozen_string_literal: true

Boto::Migration.define do
  create_table :accounts do |t|
    t.string :name, null: false, size: 120
    t.string :email, null: false, size: 255
    t.string :password_digest, null: false, size: 255
    t.boolean :demo, null: false, default: false
    t.index :email, unique: true
  end
end
