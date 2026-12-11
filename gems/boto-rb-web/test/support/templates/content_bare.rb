# frozen_string_literal: true

# Fixture: a component with no <%= content %>, so a tag with content in it is an error.
class ContentBare < Boto::Component
  selector "boto-bare"
end
