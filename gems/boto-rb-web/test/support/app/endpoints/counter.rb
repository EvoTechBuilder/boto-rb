# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: a protected view with one action that takes an argument (the page needs :auth like any endpoint).
    class Counter < Boto::PageEndpoint
      get "/counter"

      state :count, Integer, default: 0

      arg :by, Integer
      action def bump(by:)
        self.count = count + by
      end
    end
  end
end
