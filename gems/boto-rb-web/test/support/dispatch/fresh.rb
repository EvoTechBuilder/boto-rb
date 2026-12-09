# frozen_string_literal: true

# Fixture: the endpoint of DispatchFresh.
class DispatchFreshApi < Boto::Endpoint
  get "/fresh"

  def call = {}
end

# Fixture: a view whose own refresh replaces the mount on a refresh.
class DispatchFresh < Boto::View
  self.endpoint = DispatchFreshApi

  state :loaded, Boto::Boolean, default: false
  state :refreshed, Boto::Boolean, default: false

  def mount(_value)
    self.loaded = true
  end

  def refresh
    self.refreshed = true
  end
end
