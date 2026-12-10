# frozen_string_literal: true

# How long the two tokens of a session live: the access token is short, the refresh token is renewed on each use.
module Tickets::Sessions::Lifetimes
  ACCESS_SECONDS = 900
  REFRESH_SECONDS = 30 * 24 * 3600
end
