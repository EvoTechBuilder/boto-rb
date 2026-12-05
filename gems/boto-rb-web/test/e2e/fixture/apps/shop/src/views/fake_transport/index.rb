# frozen_string_literal: true

module Shop
  module Views
    module FakeTransport
      # The page runs on a MemoryTransport whose handler is in the browser (see the :fake layout): no request leaves it.
      class Index < Boto::View
        get "/fake-transport"
        layout :fake

        state :count, Integer, default: 0

        action def increment
          self.count = count + 1
        end
      end
    end
  end
end
