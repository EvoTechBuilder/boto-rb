# frozen_string_literal: true

# A buy button: the action places an order through the sales operation, with no page reload.
class Storefront::Components::BuyButton < Boto::Component
  selector "boto-buy-button"
  input :product_id, Integer
  state :message, String, default: ""

  action def buy
    input = Sales::OrderInputSchema.coerce("product_id" => product_id, "quantity" => 1)
    result = Sales::PlaceOrder.call(input)
    self.message = result.success? ? "Order #{result.value.id} placed" : result.failure.message
  end
end
