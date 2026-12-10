# frozen_string_literal: true

class Tickets::LoginInputSchema < Boto::Schema
  field :email, String, max: 255
  field :password, String, max: 128
end
