# frozen_string_literal: true

# Creates a partner and returns its key. This is the only place the key exists in clear: the database keeps the digest.
class Scheduling::Partners::Issue < Boto::Operation
  repository :partner_repository

  def call
    key = Scheduling::Partners::Key.generate
    partner = partner_repository.create(name: input, key_digest: Scheduling::Partners::Key.digest(key),
                                                   demo: false)
    { id: partner.id, name: partner.name, key: }
  end
end
