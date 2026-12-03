# frozen_string_literal: true

class Sales::PlaceOrder < Boto::Operation
  def call
    return failure(:product_not_found, "product #{input.product_id} does not exist") unless Sales::ProductRepository.find(input.product_id)
    return failure(:invalid_quantity, "quantity must be at least 1") unless input.quantity.positive?

    Sales::OrderRepository.create(product_id: input.product_id, quantity: input.quantity)
  end
end
