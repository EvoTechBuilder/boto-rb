# frozen_string_literal: true

# The due time of a ticket: a pure rule. The opening time comes from the caller, so the clock is injected.
class Tickets::Sla::Deadline < Boto::Operation
  SECONDS_PER_HOUR = 3600
  HOURS_BY_PRIORITY = { "high" => 4, "normal" => 24, "low" => 72 }.freeze

  def call
    input => { priority:, opened_at: }
    hours = HOURS_BY_PRIORITY[priority]
    return failure(:unknown_priority, "unknown priority #{priority}") unless hours

    success(opened_at + (hours * SECONDS_PER_HOUR))
  end
end
