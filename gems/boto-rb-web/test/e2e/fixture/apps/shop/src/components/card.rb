# frozen_string_literal: true

module Shop
  module Components
    # A card that takes content in its tag: its own state changes and the content stays as the page wrote it.
    class Card < Boto::Component
      selector "boto-card"

      prop :title, String
      state :clicks, Integer, default: 0

      action def bump
        self.clicks = clicks + 1
      end
    end
  end
end
