# frozen_string_literal: true

module Shop
  module Views
    module Dishes
      # The same form as dishes/new, with the name drawn by a component: its error comes through the component's prop.
      class Kit < Boto::View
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
