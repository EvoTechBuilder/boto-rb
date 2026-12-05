# frozen_string_literal: true

module Shop
  module Orders
    # An order as the orders page shows it.
    class Order < Boto::Schema
      field :id, Integer
      field :number, String
    end
    Order.compile!
  end
end
