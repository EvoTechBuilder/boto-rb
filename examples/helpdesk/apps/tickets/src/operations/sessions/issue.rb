# frozen_string_literal: true

# Starts a refresh token. A login opens a new family; a rotation keeps the family of the token it replaces.
class Tickets::Sessions::Issue < Boto::Operation
  def call
    input => { user_id:, family:, now: }
    token = Boto::Security::Token.random
    Tickets::RefreshTokenRepository.create(user_id:, family: family || Boto::Security::Token.random,
                                           token_digest: Tickets::Sessions::TokenDigest.of(token),
                                           expires_at: now + Tickets::Sessions::Lifetimes::REFRESH_SECONDS)
    success(token)
  end
end
