# frozen_string_literal: true

class Tickets::DemoAccessSchema < Boto::Schema
  field :role, String
  field :login, String
  field :password, String
  field :where, String
end
