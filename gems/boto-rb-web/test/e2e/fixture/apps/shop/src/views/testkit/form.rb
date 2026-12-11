# frozen_string_literal: true

module Shop
  module Views
    module Testkit
      # The form's states are the fields of Dishes::Create; the name field is drawn by the kit's input.
      class Form < Boto::View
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
