# frozen_string_literal: true

class Tickets::StatusInputSchema < Boto::Schema
  field :status, String, enum: Tickets::Ticket::STATUSES
end
