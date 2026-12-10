# frozen_string_literal: true

class Scheduling::Partner < Boto::Model
  field :name, String, max: 120
  field :key_digest, String, max: 64
  field :revoked_at, Time, required: false
  field :demo, Boto::Boolean
end
