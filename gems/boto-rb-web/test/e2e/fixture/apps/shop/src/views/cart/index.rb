# frozen_string_literal: true

module Shop
  module Views
    module Cart
      # The page only holds the cart component.
      class Index < Boto::View
        get "/cart"
      end
    end
  end
end
