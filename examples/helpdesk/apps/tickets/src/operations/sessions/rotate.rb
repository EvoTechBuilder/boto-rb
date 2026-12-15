# frozen_string_literal: true

# Trades a refresh token for a new one of the same family. A token that was already used is a reuse, which is how
# a stolen token shows up: the whole family is revoked, so both the thief and the owner sign in again.
class Tickets::Sessions::Rotate < Boto::Operation
  repository :user_repository

  def call
    input => { token:, now: }
    Tickets::RefreshTokenRepository.transaction { rotate(token, now) }
  end

  private

  def rotate(token, now)
    row = token && Tickets::RefreshTokenRepository.find_by(:token_digest, Tickets::Sessions::TokenDigest.of(token))
    return failure(:invalid_token, "refresh token is not valid") unless row && usable?(row, now)
    return reuse(row, now) if row.used_at || Tickets::RefreshTokenRepository.consume(row.id, now).zero?

    issue_next(row, now)
  end

  def usable?(row, now) = row.revoked_at.nil? && row.expires_at > now

  def reuse(row, now)
    Tickets::RefreshTokenRepository.revoke_family(row.family, now)
    failure(:reused_token, "refresh token was already used: the session is revoked")
  end

  def issue_next(row, now)
    token = Tickets::Sessions::Issue.call({ user_id: row.user_id, family: row.family, now: }).value
    success({ user: user_repository.find(row.user_id), refresh_token: token })
  end
end
