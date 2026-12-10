# frozen_string_literal: true

class Kitchen::UserSchema < Boto::Schema
  field :id, Integer
  field :email, String
  field :role, String
end
