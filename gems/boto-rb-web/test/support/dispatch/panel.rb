# frozen_string_literal: true

# Fixture: the endpoint of DispatchPanel.
class DispatchPanelApi < Boto::Endpoint
  get "/panel"

  def call = {}
end

# Fixture: a view with one child component, reached by the path "dispatch-badge:0".
class DispatchPanel < Boto::View
  self.endpoint = DispatchPanelApi

  state :count, Integer, default: 0
end
