# frozen_string_literal: true

# Fixture: a child component with its own selector, an input, a mount that reads it, and one action.
class DispatchBadge < Boto::Component
  selector "dispatch-badge"
  input :count, Integer, required: true
  state :hits, Integer, default: 0
  state :total, Integer, default: 0

  def mount
    self.total = count * 10
  end

  action def hit
    self.hits = hits + 1
  end
end
