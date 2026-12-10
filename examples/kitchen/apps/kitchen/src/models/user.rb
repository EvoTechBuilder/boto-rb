# frozen_string_literal: true

class Kitchen::User < Boto::Model
  WAITER = "waiter"
  COOK = "cook"

  field :email, String, max: 255
  field :password_digest, String, max: 255
  field :role, String, max: 16
  field :demo, Boto::Boolean
end
