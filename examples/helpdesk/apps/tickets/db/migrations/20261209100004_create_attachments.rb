# frozen_string_literal: true

Boto::Migration.define do
  create_table :attachments, timestamps: false do |t|
    t.references :ticket, null: false
    t.references :author, to: :users, null: false
    t.string :filename, null: false, size: 255
    t.string :content_type, null: false, size: 100
    t.integer :size, null: false
  end
end
