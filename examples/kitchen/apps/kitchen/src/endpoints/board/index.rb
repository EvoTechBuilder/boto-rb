# frozen_string_literal: true

# The kitchen board: the orders still to deliver, and the stations the filter offers.
class Kitchen::Board::Index < Boto::Endpoint
  get "/board"
  authorize { |principal| principal[:role] == Kitchen::User::COOK }
  returns Kitchen::BoardSchema

  def call
    { orders: Kitchen::Orders::Queue.call, stations: Kitchen::Dish::STATIONS }
  end
end
