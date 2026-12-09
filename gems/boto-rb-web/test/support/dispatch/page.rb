# frozen_string_literal: true

# Fixture: the endpoint of DispatchPage: its return is the state the mount takes, from the id.
class DispatchPageApi < Boto::Endpoint
  get "/pages/:id"
  param :id, Integer
  param :page, Integer

  def call(id:, **) = { count: id, total: id * 10 }
end

# Fixture: a view with actions, a browser state, a readonly state, a server block inside an if, and a subscription.
module DispatchShipping
  def self.fee(count) = count * 2
end

class DispatchPage < Boto::View
  self.endpoint = DispatchPageApi

  state :count, Integer, default: 0
  state :open, Boto::Boolean, default: true
  state :draft, String, required: false
  state :saved, String, required: false
  state :note, String, required: false
  state :total, Integer, default: 0, readonly: true

  subscribe { ["orders:#{id}"] }

  def mount(value)
    self.count = value[:count]
    self.total = value[:total]
  end

  arg :by, Integer
  action def bump(by: 1)
    self.count = count + by
    emit :bumped, total: count
  end

  action def save
    self.saved = draft.to_s.upcase
  end
end
