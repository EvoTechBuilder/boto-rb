# frozen_string_literal: true

# Only the SHA-256 digest of a partner key is stored. The key is random, so a plain digest is enough to look it up.
module Scheduling::Partners::Key
  def self.generate = Boto::Security::Token.random

  def self.digest(key) = Boto::Security::Secrets.digest(key).unpack1("H*")
end
