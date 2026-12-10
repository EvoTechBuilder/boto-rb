# frozen_string_literal: true

module BenchWebLayout
  module Components
    # The component the layout renders on every page: an input and its own state, so each page pays for a snapshot.
    class Counter < Boto::Component
      selector "bench-counter"

      input :start, Integer
      state :clicks, Integer, default: 0

      computed def value = start + clicks

      action def increment
        self.clicks = clicks + 1
      end
    end
  end
end
