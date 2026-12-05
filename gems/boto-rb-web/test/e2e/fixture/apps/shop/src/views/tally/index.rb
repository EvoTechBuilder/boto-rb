# frozen_string_literal: true

module Shop
  module Views
    module Tally
      # The page has a hook on its counter: the hook sees the mount and each update of the page.
      class Index < Boto::View
        get "/tally"

        state :count, Integer, default: 0

        action def bump
          self.count = count + 1
        end
      end
    end
  end
end
