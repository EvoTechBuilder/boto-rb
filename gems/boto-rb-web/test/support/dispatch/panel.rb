# frozen_string_literal: true

# Fixture: a view with one child component, reached by the path "dispatch-badge:0".
class DispatchPanel < Boto::View
  get "/panel"

  state :count, Integer, default: 0
end
