# frozen_string_literal: true

module Shop
  module Views
    module Dishes
      # The form's states are the fields of Dishes::Create; a save that succeeds goes to the cart page.
      class New < Boto::View
        CATEGORIES = { "main" => "Prato principal", "dessert" => "Sobremesa" }.freeze

        form :dish, Shop::Dishes::Create

        action def save
          dish = submit(:dish)
          return unless dish

          browser.navigate("/cart")
        end
      end
    end
  end
end
