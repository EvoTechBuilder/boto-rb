# frozen_string_literal: true

class Kitchen::OrderRepository < Boto::Repository
  entity Kitchen::Order
  table :orders
end
