# frozen_string_literal: true

Boto::Migration.define do
  create_table :widgets do |t|
    t.string :name
  end
end
