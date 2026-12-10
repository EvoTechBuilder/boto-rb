# frozen_string_literal: true

class Scheduling::SlotSchema < Boto::Schema
  field :starts_at, Time
  field :ends_at, Time
end
