# frozen_string_literal: true

class Tickets::RefreshTokenRepository < Boto::Repository
  entity Tickets::RefreshToken
  table :refresh_tokens

  # One conditional update: of two rotations racing for the same token, only one changes a row (returns 1, then 0).
  def self.consume(id, at) = where_dataset(id:, used_at: nil).update(used_at: at)

  # Every token of the family stops working in the same update.
  def self.revoke_family(family, at) = where_dataset(family:, revoked_at: nil).update(revoked_at: at)
end
