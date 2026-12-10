# frozen_string_literal: true

class Scheduling::Admin::SessionSchema < Boto::Schema
  field :token, String
  field :expires_in, Integer
end
