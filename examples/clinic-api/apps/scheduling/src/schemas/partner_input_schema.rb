# frozen_string_literal: true

class Scheduling::PartnerInputSchema < Boto::Schema
  field :name, String, max: 120
end
