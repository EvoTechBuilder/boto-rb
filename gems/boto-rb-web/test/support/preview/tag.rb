# frozen_string_literal: true

# Fixture: a project's component, found by Boto::Component.render through the project's Components module.
module PreviewProject
  module Components
    class Tag < Boto::Component
      selector "preview-tag"
      prop :label, String
    end
  end
end
