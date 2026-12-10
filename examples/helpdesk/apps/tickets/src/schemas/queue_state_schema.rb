# frozen_string_literal: true

class Tickets::QueueStateSchema < Boto::Schema
  field :items, [Tickets::TicketSchema]
end
