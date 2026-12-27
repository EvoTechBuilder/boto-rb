# frozen_string_literal: true

module Shop
  module Views
    module Ui
      class Index < Boto::View
        CATEGORIES = {
          "Salgados" => { "main" => "Prato principal", "soldout" => "Esgotado" },
          "Doces" => { "dessert" => "Sobremesa", "pudding" => "Pudim" }
        }.freeze
        TABLES = (1..60).map { |number| { id: number.to_s, name: "Mesa #{number}" } }.freeze

        state :confirming, Boto::Boolean, default: false
        state :count, Integer, default: 0

        state :table, String, default: "40"
        state :tables, [TableSchema], default: TABLES
        state :fruit, String, default: ""

        form :dish, Shop::Dishes::Create

        action def bump
          self.count = count + 1
        end

        action def destroy
          self.count = 0
          self.confirming = false
        end

        action def add_table
          self.tables = [{ id: "0", name: "Balcão" }, *TABLES]
        end

        action def save
          submit(:dish)
        end
      end
    end
  end
end
