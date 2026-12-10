# frozen_string_literal: true

# The OrderSchema hash of an order: its lines with the dish's name and station, and the total in money.
class Kitchen::Orders::Present
  def self.call(order)
    lines = Kitchen::OrderItemRepository.where(order_id: order.id, includes: :dish).map { line(_1) }
    total = Menu::OrderTotal.call(lines.map { { price: _1[:unit_price], quantity: _1[:quantity] } }).value

    { id: order.id, code: order.code, table_number: order.table_number, status: order.status, total:,
      placed_at: order.created_at, items: lines }
  end

  def self.line(item)
    { dish_id: item.dish_id, name: item.dish.name, station: item.dish.station, quantity: item.quantity,
      unit_price: item.unit_price }
  end

  private_class_method :line
end
