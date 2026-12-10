# frozen_string_literal: true

# The menu the waiter picks from. It draws the dishes it gets and tells the page which one was picked: the page keeps the
# draft, so the picker has no data of its own.
class Kitchen::Components::DishPicker < Boto::Component
  selector "kitchen-dish-picker"
  input :dishes, [Kitchen::DishSchema]

  # The button carries the dish id in data-id; an emit is the only way out of a component, and it runs in an action.
  action def pick(event) = emit(:added, dish_id: event.target.data[:id].to_i)
end
