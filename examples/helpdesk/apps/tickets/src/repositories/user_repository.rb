# frozen_string_literal: true

class Tickets::UserRepository < Boto::Repository
  entity Tickets::User
  table :users
end
