# frozen_string_literal: true

# Fixture: a view with actions, a browser state, a readonly state, a server block inside an if, and a subscription.
module DispatchShipping
  def self.fee(count) = count * 2
end

class DispatchPage < Boto::PageEndpoint
  get "/pages/:id"
  param :id, Integer
  param :page, Integer

  state :count, Integer, default: 0
  state :open, Boto::Boolean, default: true
  state :draft, String, required: false
  state :saved, String, required: false
  state :note, String, required: false
  state :total, Integer, default: 0, readonly: true

  subscribe { ["orders:#{id}"] }

  def mount
    self.count = id
    self.total = id * 10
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
