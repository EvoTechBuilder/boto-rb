# frozen_string_literal: true

# Fixture: a select component of a form kit, which takes its options as a prop.
class FormKitSelect < Boto::Component
  selector "boto-kit-select"

  model :value, String
  prop :options, [String], required: false
end
