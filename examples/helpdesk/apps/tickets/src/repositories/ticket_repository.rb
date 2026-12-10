# frozen_string_literal: true

class Tickets::TicketRepository < Boto::Repository
  entity Tickets::Ticket
  table :tickets
end
