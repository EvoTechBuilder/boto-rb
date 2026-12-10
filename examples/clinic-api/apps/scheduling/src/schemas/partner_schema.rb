# frozen_string_literal: true

# Never carries the key or its digest: a partner is listed without them.
class Scheduling::PartnerSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
  field :demo, Boto::Boolean
  field :revoked_at, Time, required: false
end
