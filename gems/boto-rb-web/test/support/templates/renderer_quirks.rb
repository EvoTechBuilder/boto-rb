# frozen_string_literal: true

# Fixture: a static attribute with the ERB closing tag in its text.
class RendererQuirks < Boto::Component
  state :n, Integer, default: 1
end
