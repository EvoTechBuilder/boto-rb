# frozen_string_literal: true

# Fixture: a component with a model and no <%= content %>, so f.submit cannot put its text in it.
class FormKitPlain < Boto::Component
  selector "boto-kit-plain"

  model :value, String
end
