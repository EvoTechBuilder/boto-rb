# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: one action, which the endpoint's authorize guards.
    class Ticket < Boto::View
      action def touch
      end
    end
  end
end
