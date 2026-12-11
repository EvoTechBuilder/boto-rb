# frozen_string_literal: true

# Fixture: the endpoint of ModelForm.
class ModelFormApi < Boto::Endpoint
  get "/model-form"

  def call = {}
end

# Fixture: a view that binds its name to a field's model.
class ModelForm < Boto::View
  self.endpoint = ModelFormApi

  state :name, String, default: "Ana"
end
