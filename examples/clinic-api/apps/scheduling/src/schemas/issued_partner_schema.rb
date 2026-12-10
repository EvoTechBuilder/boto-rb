# frozen_string_literal: true

# The only response that carries a partner key, and only when the partner is issued.
class Scheduling::IssuedPartnerSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
  field :key, String
end
