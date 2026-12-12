# frozen_string_literal: true

Boto::Migration.define do
  alter_table :widgets do |t|
    t.add :size, :integer
  end
end
