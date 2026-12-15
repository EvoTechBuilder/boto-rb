# frozen_string_literal: true

# One order on the kitchen board: its table, items and status, and the button that moves it one step. The order comes
# from its own endpoint and follows its channel, so a change made anywhere shows up here.
class Kitchen::Components::OrderCard < Boto::Component
  selector "kitchen-order-card"
  prop :order_id, Integer
  source Kitchen::Orders::Show, id: :order_id
  state :order, Kitchen::OrderSchema, required: false
  state :waited_seconds, Integer, default: 0
  state :messages, [String], default: []

  # The channel name is written here, not read from Kitchen::Orders::Channel: a component may not name the operations.
  subscribe { "order:#{order_id}" }

  def mount(value)
    self.order = value
    self.waited_seconds = seconds_since(order.placed_at)
  end

  # rubocop:disable-next Naming/PredicateMethod -- the view reads advanceable as a state name
  computed def advanceable = order.status != "delivered"

  # Whole minutes from the Integer state: the division is typed, so the browser can run it.
  computed def waited_minutes = waited_seconds / 60

  # The four statuses of Menu::OrderStatus; a value outside them reads as unknown.
  computed def status_label
    # rubocop:disable-next Style/CaseLikeIf -- computed runs in the browser, whose compiler has no case/when
    if order.status == "received"
      "Recebido"
    elsif order.status == "preparing"
      "Preparando"
    elsif order.status == "ready"
      "Pronto"
    else
      order.status == "delivered" ? "Entregue" : "Desconhecido"
    end
  end

  action def advance(event)
    self.order = call_endpoint(Kitchen::Orders::Advance, id: order_id, body: { from: event.target.data[:status] })
    self.messages = []
    emit :advanced, id: order_id
  rescue Boto::View::EndpointError => e
    # A stale status (409) or a refusal: the screen shows the order as it is now, with the reason.
    self.order = call_endpoint(Kitchen::Orders::Show, id: order_id)
    self.messages = e.messages
  end

  private

  def seconds_since(time, now: Time.now) = (now - time).to_i
end
