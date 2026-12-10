# frozen_string_literal: true

module Shop
  module Components
    # A plain HTML form in the layout: it posts without JavaScript, so it carries the csrf token itself.
    class SignOut < Boto::Component
      selector "shop-sign-out"
    end
  end
end
