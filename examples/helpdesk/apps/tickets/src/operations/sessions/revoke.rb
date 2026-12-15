# frozen_string_literal: true

# Logout: the family of the token stops working. Without a known token there is nothing to revoke.
class Tickets::Sessions::Revoke < Boto::Operation
  def call
    input => { token:, now: }
    row = token && Tickets::RefreshTokenRepository.find_by(:token_digest, Tickets::Sessions::TokenDigest.of(token))
    Tickets::RefreshTokenRepository.revoke_family(row.family, now) if row
    success
  end
end
