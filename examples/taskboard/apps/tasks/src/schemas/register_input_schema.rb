# frozen_string_literal: true

class Tasks::RegisterInputSchema < Boto::Schema
  field :name, String, max: 120
  field :email, String, max: 255
  field :password, String, max: 128
end
