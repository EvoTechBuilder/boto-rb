# frozen_string_literal: true

Boto::Migration.define do
  create_table :channel_versions, timestamps: false do |t|
    # The name of a pub/sub channel ("ticket:7", "queue"); the version is the id of its last event.
    t.string :name, null: false, size: 100
    t.integer :version, null: false, default: 0
    t.index :name, unique: true
  end
end
