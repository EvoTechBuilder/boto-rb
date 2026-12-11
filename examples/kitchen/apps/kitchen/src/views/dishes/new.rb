# frozen_string_literal: true

# The cook's menu page. The form's fields come from the create endpoint's body: a text, a select of the stations, a
# decimal and an integer, each with its schema's limits. Saving adds the dish to the list and clears the form.
class Kitchen::Views::Dishes::New < Boto::View
  state :dishes, [Kitchen::DishSchema], default: []
  form :dish, Kitchen::Dishes::Create

  def title = "Cardápio"

  def mount(value)
    self.dishes = value[:dishes]
  end

  action def save
    dish = submit(:dish) or return

    self.dishes = dishes + [Kitchen::DishSchema.coerce(dish)]
    reset(:dish)
    browser.focus("#dish_name")
  end
end
