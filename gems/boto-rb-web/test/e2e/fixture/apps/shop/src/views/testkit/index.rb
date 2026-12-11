# frozen_string_literal: true

module Shop
  module Views
    module Testkit
      # The kit's components on one page: the card's content calls bump, and the input binds to name.
      class Index < Boto::View
        state :count, Integer, default: 0
        state :name, String, default: ""

        action def bump
          self.count = count + 1
        end
      end
    end
  end
end
