# frozen_string_literal: true

class Kitchen::OrderItemRepository < Boto::Repository
  entity Kitchen::OrderItem
  table :order_items
end
