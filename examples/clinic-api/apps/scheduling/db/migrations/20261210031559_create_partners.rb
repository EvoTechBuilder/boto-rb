# frozen_string_literal: true

Boto::Migration.define do
  create_table :partners, timestamps: false do |t|
    t.string :name, null: false, size: 120
    # SHA-256 hex of the key: the key itself is shown once, when the partner is issued.
    t.string :key_digest, null: false, size: 64
    t.time :revoked_at
    t.boolean :demo, null: false, default: false
    t.index :key_digest, unique: true
  end
end
