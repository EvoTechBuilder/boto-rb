# frozen_string_literal: true

# Publishes the status of an order to the queue and to its own channel. Call it after the transaction has committed:
# publish refuses to run inside one, and a subscriber must never see a change that could still roll back.
module Kitchen::Orders::Announce
  def announce(order)
    event = { id: order[:id], status: order[:status] }
    publish(Kitchen::Orders::Channel::QUEUE, :order, event)
    publish(Kitchen::Orders::Channel.order(order[:id]), :order, event)
  end
end
