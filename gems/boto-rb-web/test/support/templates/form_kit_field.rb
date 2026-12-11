# frozen_string_literal: true

# Fixture: a field component of a form kit. It declares some of a native input's props, so the others stay out of its tag.
class FormKitField < Boto::Component
  selector "boto-kit-field"

  model :value, String
  prop :name, String, required: false
  prop :id, String, required: false
  prop :required, Boto::Boolean, required: false
  prop :maxlength, Integer, required: false
  prop :error, String, required: false
end
