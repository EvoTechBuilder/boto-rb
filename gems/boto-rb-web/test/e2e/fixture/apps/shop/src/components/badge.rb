# frozen_string_literal: true

module Shop
  module Components
    # A child component: its label is an input, so the page that holds it changes the label from outside.
    class Badge < Boto::Component
      selector "shop-badge"
      input :label, String
    end
  end
end
