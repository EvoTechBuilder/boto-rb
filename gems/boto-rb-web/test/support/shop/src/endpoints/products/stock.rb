# frozen_string_literal: true

module ShopProject
  module Products
    # Fixture: the stock of a product. Product 9 is closed to the shop, so a source that reads it fails the page.
    class Stock < Boto::Endpoint
      get "/products/:id/stock"
      param :id, Integer
      returns StockSchema

      def call(id:)
        raise Boto::Error::Forbidden, "stock of product #{id} is closed" if id == 9

        { count: id * 10 }
      end
    end
  end
end
