# frozen_string_literal: true

# The pub/sub channels of the orders: the kitchen queue, and one channel per order for the page that shows it.
module Kitchen::Orders::Channel
  QUEUE = "orders"

  def self.order(id) = "order:#{id}"
end
