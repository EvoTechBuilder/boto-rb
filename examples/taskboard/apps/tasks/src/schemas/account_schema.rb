# frozen_string_literal: true

class Tasks::AccountSchema < Boto::Schema
  field :id, Integer
  field :name, String, max: 120
  field :email, String, max: 255
end
