# frozen_string_literal: true

class Kitchen::DemoAccessSchema < Boto::Schema
  field :role, String
  field :login, String
  field :password, String
end
