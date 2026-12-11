# frozen_string_literal: true

# The waiter's page for a new order. The draft lives in the session storage, so a reload keeps it. The table is the
# create endpoint's form field; placing submits it with the lines: a 422 stays on this page, the table's message next to
# its field (which gets the focus) and the others above the form.
class Kitchen::Views::Orders::New < Boto::View
  state :dishes, [Kitchen::DishSchema], default: []
  form :order, Kitchen::Orders::Create, store: :session
  state :lines, [Kitchen::DraftLineSchema], default: [], store: :session

  def title = "Novo pedido"

  def mount(value)
    self.dishes = value[:dishes]
  end

  computed def total = lines.sum { _1.price * _1.quantity }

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
    order = submit(:order, items: lines.map { { dish_id: _1.dish_id, quantity: _1.quantity } }) or return
    self.lines = []
    reset(:order)
    browser.navigate("/orders/#{order[:id]}")
  end

  private

  def draft_line(dish, quantity)
    Kitchen::DraftLineSchema.coerce(dish_id: dish.id, name: dish.name, price: dish.price, quantity:)
  end
end
