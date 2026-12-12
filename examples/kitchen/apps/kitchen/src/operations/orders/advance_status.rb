# frozen_string_literal: true

# Moves an order one step. The request names the status the cook saw (from): a stale screen gets a conflict instead of
# skipping a step. The event goes out after the update, like the placing of an order.
class Kitchen::Orders::AdvanceStatus < Boto::Operation
  repository :order_repository
  include Kitchen::Orders::Announce

  def call
    order = order_repository.find(input[:id]) or return failure(:not_found, "no order #{input[:id]}")
    return failure(:conflict, "the order is already #{order.status}") unless order.status == input[:from]

    moved = Menu::AdvanceOrder.call(status: order.status, role: input[:role])
    return refusal(moved.failure) if moved.failure?

    data = Kitchen::Orders::Present.call(order_repository.update(order.id, status: moved.value))
    announce(data)
    success(data)
  end

  private

  # A delivered order has no next step: that is a conflict with its state, not a bad input.
  def refusal(error)
    code = error.code == :final_status ? :conflict : error.code
    failure(code, error.message)
  end
end
