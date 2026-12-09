# frozen_string_literal: true

# A buy button: the action calls the endpoint that places the order, with no page reload.
class Storefront::Components::BuyButton < Boto::Component
  selector "boto-buy-button"
  input :product_id, Integer
  state :message, String, default: ""

  action def buy
    order = call_endpoint(Storefront::Orders::Create, body: { product_id:, quantity: 1 })
    self.message = "Order #{order[:id]} placed"
  rescue Boto::View::EndpointError => error
    self.message = error.messages.first
  end
end
