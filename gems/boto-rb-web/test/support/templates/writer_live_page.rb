# frozen_string_literal: true

# Fixture: a view that subscribes, so its module is live.
class WriterLivePage < Boto::View
  get "/writer/live"

  subscribe { ["orders:1"] }
end
