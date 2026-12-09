# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: a view with a state and an action, behind an endpoint that skips :auth.
    class Open < Boto::View
      state :hits, Integer, default: 0

      action def ping
        self.hits = hits + 1
      end
    end
  end
end
