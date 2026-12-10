# frozen_string_literal: true

# The conversation of a ticket as its stream sends it first.
class Tickets::TicketStateSchema < Boto::Schema
  field :ticket, Tickets::TicketSchema
  field :messages, [Tickets::MessageSchema]
end
