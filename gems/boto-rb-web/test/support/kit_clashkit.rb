# frozen_string_literal: true

# Fixture: a second kit's component with the testkit's prefix, so two kits can share a selector.
module Boto
  module UI
    module Clashkit
      module Components
        class Card < Boto::Component
          selector "card"
        end
      end
    end
  end
end
