# frozen_string_literal: true

class Tickets::TicketSchema < Boto::Schema
  field :id, Integer
  field :subject, String
  field :status, String, enum: Tickets::Ticket::STATUSES
  field :priority, String, enum: Tickets::Ticket::PRIORITIES
  field :customer_id, Integer
  field :agent_id, Integer, required: false
  field :opened_at, Time
  field :due_at, Time
end
