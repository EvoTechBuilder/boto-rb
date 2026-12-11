# frozen_string_literal: true

# Fixture: the endpoint of ModelUnbound.
class ModelUnboundApi < Boto::Endpoint
  get "/model-unbound"

  def call = {}
end

# Fixture: a view that binds a model to a component with no model.
class ModelUnbound < Boto::View
  self.endpoint = ModelUnboundApi

  state :name, String, default: "Ana"
end
