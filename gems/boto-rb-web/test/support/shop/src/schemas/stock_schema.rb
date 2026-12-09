# frozen_string_literal: true

module ShopProject
  # Fixture: the stock of one product, read by the stock badge through its source.
  class StockSchema < Boto::Schema
    field :count, Integer
  end
end
