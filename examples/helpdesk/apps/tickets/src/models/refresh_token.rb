# frozen_string_literal: true

class Tickets::RefreshToken < Boto::Model
  field :user_id, Integer
  field :family, String, max: 64
  field :token_digest, String, max: 64
  field :expires_at, Time
  field :used_at, Time, required: false
  field :revoked_at, Time, required: false
end
