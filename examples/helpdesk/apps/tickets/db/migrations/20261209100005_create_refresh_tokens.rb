# frozen_string_literal: true

Boto::Migration.define do
  create_table :refresh_tokens, timestamps: false do |t|
    t.references :user, to: :users, null: false
    # The family groups the tokens of one login: reusing one of them revokes all of them.
    t.string :family, null: false, size: 64
    # Only the SHA-256 digest is stored; the token itself is never kept.
    t.string :token_digest, null: false, size: 64
    t.time :expires_at, null: false
    t.time :used_at, null: true
    t.time :revoked_at, null: true
    t.index :token_digest, unique: true
    t.index :family
  end
end
