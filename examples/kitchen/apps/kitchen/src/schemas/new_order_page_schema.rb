# frozen_string_literal: true

class Kitchen::NewOrderPageSchema < Boto::Schema
  field :dishes, [Kitchen::DishSchema]
end
