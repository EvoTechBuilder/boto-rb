# frozen_string_literal: true

# A component whose props have defaults, for the literal attributes of its tag.
class LiteralTag < Boto::Component
  selector "boto-literal-tag"
  prop :tone, String, default: "neutral", enum: %w[neutral warning it's]
  prop :size, Integer, default: 2
  prop :solid, Boto::Boolean, default: false
  prop :on, Date, required: false
end
