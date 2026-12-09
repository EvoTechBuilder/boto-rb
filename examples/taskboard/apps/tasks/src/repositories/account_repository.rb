# frozen_string_literal: true

class Tasks::AccountRepository < Boto::Repository
  entity Tasks::Account
  table :accounts
end
