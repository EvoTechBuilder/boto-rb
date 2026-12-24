# frozen_string_literal: true

class Boto::UI::Core::Components::Dialog < Boto::Component
  selector "dialog"
  model :open, Boto::Boolean, default: false
  prop :title, String, required: true
end
