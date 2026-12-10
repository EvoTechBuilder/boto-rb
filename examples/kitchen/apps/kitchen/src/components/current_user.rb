# frozen_string_literal: true

# The signed-in user, from the endpoint of its own: the e-mail and the role the screen shows.
class Kitchen::Components::CurrentUser < Boto::Component
  selector "kitchen-current-user"
  source Kitchen::Me::Show
  state :me, Kitchen::UserSchema, required: false

  def mount(value)
    self.me = value
  end
end
