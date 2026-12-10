# frozen_string_literal: true

# Creates a partner and returns its key. This is the only place the key exists in clear: the database keeps the digest.
class Scheduling::Partners::Issue < Boto::Operation
  def call
    key = Scheduling::Partners::Key.generate
    partner = Scheduling::PartnerRepository.create(name: input, key_digest: Scheduling::Partners::Key.digest(key),
                                                   demo: false)
    { id: partner.id, name: partner.name, key: }
  end
end
