# frozen_string_literal: true

# The X-API-Key of a partner. The keys live in the database as digests, so this scheme has no keys: overriding
# authenticate makes the ApiKey skip its own keys option.
class Scheduling::Middlewares::Auth::PartnerKey < Boto::Authentication::ApiKey
  def authenticate(key)
    partner = Scheduling::PartnerRepository.find_active_by_digest(Scheduling::Partners::Key.digest(key))
    return unless partner

    { partner_id: partner.id, name: partner.name, demo: partner.demo, key_digest: partner.key_digest }.freeze
  end
end
