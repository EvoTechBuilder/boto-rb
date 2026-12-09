# frozen_string_literal: true

Boto::Migration.define do
  create_table :memberships do |t|
    t.references :board
    t.references :account
    t.index %i[board_id account_id], unique: true
  end
end
