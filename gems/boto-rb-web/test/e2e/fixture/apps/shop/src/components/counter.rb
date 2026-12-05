# frozen_string_literal: true

module Shop
  module Components
    # A child with its own state: it shows its input plus its own clicks.
    class Counter < Boto::Component
      selector "shop-counter"

      input :start, Integer
      state :clicks, Integer, default: 0

      computed def value = start + clicks

      action def increment
        self.clicks = clicks + 1
      end
    end
  end
end
