# frozen_string_literal: true

# The kitchen queue: the orders still to deliver, filtered by station. The queue follows the "orders" channel, and a
# card that advances an order reports it, so the queue runs its endpoint again.
class Kitchen::Views::Board::Index < Boto::View
  state :orders, [Kitchen::OrderSchema], default: []
  state :stations, [String], default: []
  state :station, String, default: "", store: :local

  # The channel name is written here, not read from Kitchen::Orders::Channel: a view may not name the operations.
  subscribe { "orders" }

  def title = "Cozinha"

  def mount(value)
    self.orders = value[:orders]
    self.stations = value[:stations]
  end

  computed def visible_orders
    station == "" ? orders : orders.select { |order| order.items.any? { |item| item.station == station } }
  end

  arg :station, String
  action def filter(station:)
    self.station = station
  end

  action def queue_changed = reload
end
