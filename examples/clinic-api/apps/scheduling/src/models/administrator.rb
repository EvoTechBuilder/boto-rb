# frozen_string_literal: true

class Scheduling::Administrator < Boto::Model
  field :email, String, max: 255
  field :password_digest, String, max: 255
  field :demo, Boto::Boolean
end
