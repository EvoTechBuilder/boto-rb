# frozen_string_literal: true

class Sales::OrderRepository < Boto::Repository
  entity Sales::Order
  table :orders
end
