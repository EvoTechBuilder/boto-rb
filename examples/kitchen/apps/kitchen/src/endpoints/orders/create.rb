# frozen_string_literal: true

# Only the waiter places an order. A failure (no items, an unknown dish) answers 422 with the reason.
class Kitchen::Orders::Create < Boto::Endpoint
  post "/orders"
  status 201
  authorize { |principal| principal[:role] == Kitchen::User::WAITER }
  body Kitchen::OrderInputSchema
  errors 403, 422
  returns Kitchen::OrderSchema

  def call(body:)
    Kitchen::Orders::Place.call(table_number: body.table_number, items: lines_of(body))
  end

  private

  def lines_of(body)
    body.items.map { { dish_id: _1.dish_id, quantity: _1.quantity } }
  end
end
