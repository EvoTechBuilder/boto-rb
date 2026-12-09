# frozen_string_literal: true

class Tasks::DemoAccessSchema < Boto::Schema
  field :role, String
  field :login, String
  field :password, String
  field :where, String
end
