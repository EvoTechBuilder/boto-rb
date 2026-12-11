# frozen_string_literal: true

# Fixture: a field with a model, the value a tag binds with [(model)].
class ModelField < Boto::Component
  selector "boto-model-field"

  model :value, String
  prop :label, String
end
