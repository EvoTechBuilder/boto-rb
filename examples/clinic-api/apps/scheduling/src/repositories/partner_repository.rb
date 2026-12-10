# frozen_string_literal: true

class Scheduling::PartnerRepository < Boto::Repository
  entity Scheduling::Partner
  table :partners

  # A revoked partner has no active key, so its key finds nothing.
  def self.find_active_by_digest(digest) = where(key_digest: digest, revoked_at: nil).first
end
