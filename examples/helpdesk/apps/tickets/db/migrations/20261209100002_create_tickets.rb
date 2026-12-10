# frozen_string_literal: true

Boto::Migration.define do
  create_table :tickets, timestamps: false do |t|
    t.string :subject, null: false, size: 200
    t.string :status, null: false, size: 20
    t.string :priority, null: false, size: 20
    t.references :customer, to: :users, null: false
    t.references :agent, to: :users, null: true
    t.time :opened_at, null: false
    t.time :due_at, null: false
    t.index %i[status due_at]
  end
end
