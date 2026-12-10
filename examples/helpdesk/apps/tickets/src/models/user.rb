# frozen_string_literal: true

class Tickets::User < Boto::Model
  ROLES = %w[customer agent].freeze

  field :email, String, max: 255
  field :name, String, max: 120
  field :password_digest, String, max: 255
  field :role, String, enum: ROLES
  field :demo, Boto::Boolean
end
