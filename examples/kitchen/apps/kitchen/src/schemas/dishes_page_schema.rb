# frozen_string_literal: true

class Kitchen::DishesPageSchema < Boto::Schema
  field :dishes, [Kitchen::DishSchema]
end
