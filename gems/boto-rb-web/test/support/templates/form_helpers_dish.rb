# frozen_string_literal: true

# Fixture: a view with a form whose template uses the form helpers.
module FormHelpersFixture
  CATEGORIES = { "main" => "Prato principal", "dessert" => "Sobremesa" }.freeze

  class DishSchema < Boto::Schema
    field :name, String, max: 80
    field :quantity, Integer, min: 1, required: false
    field :price, BigDecimal, precision: 6, scale: 2, required: false
    field :notes, String, max: 500, required: false
    field :vegan, Boto::Boolean, required: false
    field :category, String
    field :supplier_id, Integer, required: false
  end

  class SupplierSchema < Boto::Schema
    field :id, Integer
    field :name, String
  end

  class Dish < Boto::Endpoint
    post "/dishes"
    body DishSchema
  end

  module Views
    class Dish < Boto::View
      self.endpoint = FormHelpersFixture::Dish

      form :dish, FormHelpersFixture::Dish
      state :suppliers, [FormHelpersFixture::SupplierSchema], default: []

      action def save; end
    end
  end
end
