# frozen_string_literal: true

module ShopProject
  module Components
    # Fixture: the stock of the product its input names; the source takes the input as the endpoint's id.
    class StockBadge < Boto::Component
      selector "boto-stock-badge"
      input :product_id, Integer
      source ShopProject::Products::Stock, id: :product_id
      state :stock, StockSchema, required: false

      def mount(stock)
        self.stock = stock
      end
    end
  end
end
