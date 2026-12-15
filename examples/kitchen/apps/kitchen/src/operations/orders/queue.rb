# frozen_string_literal: true

# The orders the kitchen still has to deliver, the oldest first.
class Kitchen::Orders::Queue
  DELIVERED = Menu::OrderStatus::STATUSES.last

  def self.call
    Kitchen::OrderRepository.all(order: %i[created_at id])
                            .reject { it.status == DELIVERED }
                            .map { Kitchen::Orders::Present.call(it) }
  end
end
