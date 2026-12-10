# frozen_string_literal: true

class Kitchen::UserRepository < Boto::Repository
  entity Kitchen::User
  table :users
end
