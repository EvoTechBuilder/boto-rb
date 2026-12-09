# frozen_string_literal: true

class Tasks::Account < Boto::Model
  field :name, String, max: 120
  field :email, String, max: 255
  field :password_digest, String, max: 255
  field :demo, Boto::Boolean
end
