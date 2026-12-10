# frozen_string_literal: true

# The menu the waiter picks from, grouped by station so the lines of one station sit together.
class Kitchen::Orders::New < Boto::Endpoint
  get "/orders/new"
  authorize { |principal| principal[:role] == Kitchen::User::WAITER }
  returns Kitchen::NewOrderPageSchema

  def call
    { dishes: Kitchen::DishRepository.all(order: %i[station name]) }
  end
end
