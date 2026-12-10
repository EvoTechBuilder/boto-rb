# frozen_string_literal: true

class Scheduling::DemoAccessSchema < Boto::Schema
  field :role, String
  field :login, String, required: false
  field :password, String, required: false
  field :key, String, required: false
  field :where, String
end
