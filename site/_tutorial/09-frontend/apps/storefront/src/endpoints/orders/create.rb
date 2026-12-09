# frozen_string_literal: true

# Places an order for the storefront: the sales operation does the work. A button calls it in process, so it has
# no :auth of its own (the sales endpoint needs a token, and the browser has none to send).
class Storefront::Orders::Create < Boto::Endpoint
  post "/orders"
  body Sales::OrderInputSchema
  returns Sales::OrderSchema

  def call(body:)
    result = Sales::PlaceOrder.call(body)
    return result.value if result.success?

    not_found(result.failure.message) if result.failure.code == :product_not_found
    unprocessable([{ param: "quantity", message: result.failure.message }])
  end
end
