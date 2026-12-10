# frozen_string_literal: true

# The stored form of a refresh token: a digest, so a database leak does not hand out working tokens.
module Tickets::Sessions::TokenDigest
  def self.of(token) = OpenSSL::Digest::SHA256.hexdigest(token)
end
