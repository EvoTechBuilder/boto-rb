# frozen_string_literal: true

class Kitchen::DishRepository < Boto::Repository
  entity Kitchen::Dish
  table :dishes
end
