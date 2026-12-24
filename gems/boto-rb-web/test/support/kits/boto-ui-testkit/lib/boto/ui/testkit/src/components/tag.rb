# frozen_string_literal: true

class Boto::UI::Testkit::Components::Tag < Boto::Component
  selector "tag"
  prop :tone, String, default: "neutral"
  prop :solid, Boto::Boolean, default: false
end
