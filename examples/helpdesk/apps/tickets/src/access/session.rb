# frozen_string_literal: true

# The short-lived access token (JWT) of a user; the refresh token travels in its own cookie.
module Tickets::Access::Session
  def self.access_token(user, auth:)
    auth.issue_token({ sub: user.id, role: user.role }, expires_in: Tickets::Sessions::Lifetimes::ACCESS_SECONDS)
  end
end
