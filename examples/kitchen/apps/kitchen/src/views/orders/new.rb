# frozen_string_literal: true

# The waiter's page for a new order. The draft lives in the session storage, so a reload keeps it. Placing it calls the
# create endpoint: a 422 stays on this page with its messages, and the table field gets the focus.
class Kitchen::Views::Orders::New < Boto::View
  state :dishes, [Kitchen::DishSchema], default: []
  state :table_number, Integer, required: false, store: :session
  state :lines, [Kitchen::DraftLineSchema], default: [], store: :session
  state :messages, [String], default: []

  def title = "Novo pedido"

  def mount(value)
    self.dishes = value[:dishes]
  end

  computed def total = lines.sum { _1.price * _1.quantity }

  # The picker's input takes the hash of the schema, not an instance of it (a child renders from hashes).
  computed def dish_rows = dishes.map { { id: _1.id, name: _1.name, station: _1.station, price: _1.price, prep_minutes: _1.prep_minutes } }

  arg :dish_id, Integer
  action def add(dish_id:)
    dish = dishes.find { _1.id == dish_id } or return

    self.lines = if lines.any? { _1.dish_id == dish_id }
                   lines.map { _1.dish_id == dish_id ? draft_line(dish, _1.quantity + 1) : _1 }
                 else
                   lines + [draft_line(dish, 1)]
                 end
  end

  # The remove button sends its dish id in data-id, as the picker does.
  action def remove(event)
    dish_id = event.target.data[:id].to_i
    self.lines = lines.reject { _1.dish_id == dish_id }
  end

  action def place
    order = call_endpoint(Kitchen::Orders::Create, body: order_body)
    clear_draft
    browser.navigate("/orders/#{order[:id]}")
  rescue Boto::View::EndpointError => error
    self.messages = error.messages
    browser.focus("#table")
  end

  private

  def order_body
    { table_number:, items: lines.map { { dish_id: _1.dish_id, quantity: _1.quantity } } }
  end

  def clear_draft
    self.lines = []
    self.table_number = nil
    self.messages = []
  end

  def draft_line(dish, quantity)
    Kitchen::DraftLineSchema.coerce(dish_id: dish.id, name: dish.name, price: dish.price, quantity:)
  end
end
