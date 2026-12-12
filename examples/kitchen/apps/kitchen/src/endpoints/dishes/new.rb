# frozen_string_literal: true

# The cook's menu page: the dishes there are, and the form that adds one.
class Kitchen::Dishes::New < Boto::Endpoint
  repository :dish_repository
  get "/dishes/new"
  authorize { |principal| principal[:role] == Kitchen::User::COOK }
  returns Kitchen::DishesPageSchema

  def call
    { dishes: dish_repository.all(order: %i[station name]) }
  end
end
