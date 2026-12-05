# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: skips :auth, so the page and its action answer without a token.
    class Open < Boto::PageEndpoint
      get "/open"
      skip :auth

      state :hits, Integer, default: 0

      action def ping
        self.hits = hits + 1
      end
    end
  end
end
