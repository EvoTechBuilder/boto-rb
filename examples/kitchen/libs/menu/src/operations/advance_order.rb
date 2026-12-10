# frozen_string_literal: true

# Moves an order to its next status. Only the cook may do it, and only forward: the next status is the only target.
class Menu::AdvanceOrder < Boto::Operation
  def initialize(status:, role:)
    super()
    @status = status
    @role = role
  end

  def call
    return failure(:forbidden, "only the cook advances an order") unless @role == Menu::OrderStatus::COOK_ROLE
    return failure(:unknown_status, "unknown status: #{@status}") unless Menu::OrderStatus.known?(@status)

    next_status = Menu::OrderStatus.next_of(@status)
    return failure(:final_status, "a delivered order does not advance") unless next_status

    success(next_status)
  end
end
