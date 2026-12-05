# frozen_string_literal: true

module Shop
  module Cart
    # The page only holds the cart component.
    class Index < Boto::PageEndpoint
      get "/cart"
    end
  end
end
