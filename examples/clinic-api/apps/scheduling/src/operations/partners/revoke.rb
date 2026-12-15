# frozen_string_literal: true

# Revoking stops the partner's key at once. The demo partner cannot be revoked, so the public demo keeps working.
class Scheduling::Partners::Revoke < Boto::Operation
  repository :partner_repository

  def call
    input => { id:, now: }
    partner = partner_repository.find(id)
    return failure(:partner_not_found, "partner #{id} does not exist") unless partner
    return failure(:demo_partner, "the demo partner cannot be revoked") if partner.demo

    partner_repository.update(partner.id, revoked_at: now)
  end
end
