# frozen_string_literal: true

Boto::Migration.define do
  create_table :messages, timestamps: false do |t|
    t.references :ticket, null: false
    t.references :author, to: :users, null: false
    t.string :text, null: false, size: 4000
  end
end
