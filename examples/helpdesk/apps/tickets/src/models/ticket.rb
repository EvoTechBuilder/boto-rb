# frozen_string_literal: true

class Tickets::Ticket < Boto::Model
  OPEN = "open"
  IN_PROGRESS = "in_progress"
  CLOSED = "closed"
  STATUSES = [OPEN, IN_PROGRESS, CLOSED].freeze
  PRIORITIES = %w[low normal high].freeze

  field :subject, String, max: 200
  field :status, String, enum: STATUSES
  field :priority, String, enum: PRIORITIES
  field :customer_id, Integer
  field :agent_id, Integer, required: false
  field :opened_at, Time
  field :due_at, Time
end
