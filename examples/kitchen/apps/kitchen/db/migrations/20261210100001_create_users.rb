# frozen_string_literal: true

Boto::Migration.define do
  create_table :users do |t|
    t.string :email, null: false, size: 255
    t.string :password_digest, null: false, size: 255
    t.string :role, null: false, size: 16
    t.boolean :demo, null: false, default: false
    t.index :email, unique: true
  end
end
