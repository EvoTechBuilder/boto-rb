# frozen_string_literal: true

# Fixture: the endpoint of StyledOrderShow.
class StyledOrderShowApi < Boto::Endpoint
  get "/orders/show"

  def call = {}
end

# Fixture: a view with its own .css next to it, scoped like a component.
class StyledOrderShow < Boto::View
  self.endpoint = StyledOrderShowApi
end
