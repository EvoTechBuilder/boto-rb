# frozen_string_literal: true

module Shop
  module Views
    module Ui
      class Index < Boto::View
        CATEGORIES = { "main" => "Prato principal", "dessert" => "Sobremesa" }.freeze

        state :confirming, Boto::Boolean, default: false
        state :count, Integer, default: 0

        form :dish, Shop::Dishes::Create

        action def bump
          self.count = count + 1
        end

        action def destroy
          self.count = 0
          self.confirming = false
        end

        action def save
          submit(:dish)
        end
      end
    end
  end
end
