# frozen_string_literal: true

# The waiter follows one order. The mount takes the endpoint's return; the channel only signals a change of status, so
# the page runs the endpoint again and never reads the data from the message.
class Kitchen::Views::Orders::Show < Boto::View
  state :order, Kitchen::OrderSchema, required: false

  # The channel of Kitchen::Orders::Channel.order; the view names it here, as operations are off limits to a view.
  subscribe { "order:#{id}" }

  def title = "Pedido"

  def mount(value)
    self.order = value
  end

  action def copy_code = browser.copy(order.code)
end
