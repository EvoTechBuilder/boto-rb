# frozen_string_literal: true

# The order as the page of a table shows it. Any signed-in user may read it.
class Kitchen::Orders::Show < Boto::Endpoint
  repository :order_repository
  get "/orders/:id"
  param :id, Integer
  errors 404
  returns Kitchen::OrderSchema

  def call(id:)
    order = order_repository.find(id) or not_found("no order with id #{id}")

    Kitchen::Orders::Present.call(order)
  end
end
