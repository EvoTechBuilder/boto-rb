# frozen_string_literal: true

# Mounts the home endpoint's return into state, and changes the count on the server when the browser clicks.
class Storefront::Views::Home::Index < Boto::View
  state :count, Integer, default: 0

  def mount(value)
    self.count = value[:count]
  end

  arg :by, Integer
  action def bump(by:)
    self.count = count + by
  end
end
