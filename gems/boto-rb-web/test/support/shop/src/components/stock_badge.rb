# frozen_string_literal: true

module ShopProject
  module Components
    # Fixture: the stock of the product its input names; the source takes the input as the endpoint's id. It
    # subscribes to the product's stock channel, so a page that renders it streams its changes.
    class StockBadge < Boto::Component
      selector "boto-stock-badge"
      input :product_id, Integer
      source ShopProject::Products::Stock, id: :product_id
      state :stock, StockSchema, required: false

      subscribe { "stock:#{product_id}" }

      def mount(stock)
        self.stock = stock
      end
    end
  end
end
