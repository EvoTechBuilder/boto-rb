# frozen_string_literal: true

class Boto::UI::Testkit::Components::Input < Boto::Component
  selector "input"
  model :value, String
  prop :error, String, required: false
end
