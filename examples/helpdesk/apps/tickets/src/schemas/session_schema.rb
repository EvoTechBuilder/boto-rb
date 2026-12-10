# frozen_string_literal: true

class Tickets::SessionSchema < Boto::Schema
  field :token, String
  field :expires_in, Integer
end
