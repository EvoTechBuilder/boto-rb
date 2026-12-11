# frozen_string_literal: true

# Fixture: a component that takes content in its tag, where its <%= content %> goes.
class ContentCard < Boto::Component
  selector "boto-card"
  prop :title, String
end
