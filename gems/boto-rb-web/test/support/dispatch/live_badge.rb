# frozen_string_literal: true

# Fixture: a component that subscribes, so a page that renders it in its layout is live.
class DispatchLiveBadge < Boto::Component
  selector "dispatch-live"
  input :count, Integer, required: true

  subscribe { "live:#{count}" }
end
