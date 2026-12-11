# frozen_string_literal: true

# The cook's menu page: the dishes there are, and the form that adds one.
class Kitchen::Dishes::New < Boto::Endpoint
  get "/dishes/new"
  authorize { |principal| principal[:role] == Kitchen::User::COOK }
  returns Kitchen::DishesPageSchema

  def call
    { dishes: Kitchen::DishRepository.all(order: %i[station name]) }
  end
end
