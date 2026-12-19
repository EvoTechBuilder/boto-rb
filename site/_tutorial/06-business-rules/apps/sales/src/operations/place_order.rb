# frozen_string_literal: true

class Sales::PlaceOrder < Boto::Operation
  repositories :product_repository, :order_repository

  def call
    unless product_repository.find(input.product_id)
      return failure(:product_not_found,
                     "product #{input.product_id} does not exist")
    end
    return failure(:invalid_quantity, "quantity must be at least 1") unless input.quantity.positive?

    order_repository.create(product_id: input.product_id, quantity: input.quantity)
  end
end
