# frozen_string_literal: true

module Shop
  module Catalog
    # One product of the cart's catalog.
    class Item < Boto::Schema
      field :id, Integer
      field :name, String
      field :price, BigDecimal
    end
    Item.compile!
  end
end
