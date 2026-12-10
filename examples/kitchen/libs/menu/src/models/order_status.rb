# frozen_string_literal: true

# The way an order goes through the kitchen: one step forward at a time, and the last status has no next one.
module Menu::OrderStatus
  STATUSES = %w[received preparing ready delivered].freeze
  COOK_ROLE = "cook"

  def self.known?(status) = STATUSES.include?(status)

  # nil after delivered: an order does not move past its last status.
  def self.next_of(status)
    index = STATUSES.index(status)
    STATUSES[index + 1] if index
  end
end
