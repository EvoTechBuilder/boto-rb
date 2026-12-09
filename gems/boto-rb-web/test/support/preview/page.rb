# frozen_string_literal: true

require_relative "tag"

# Fixture: a project's view with a state and a child component.
module PreviewProject
  # Fixture: the endpoint of the preview view.
  class Page < Boto::Endpoint
    get "/preview"

    def call = {}
  end

  module Views
    class Page < Boto::View
      self.endpoint = PreviewProject::Page

      state :count, Integer, default: 0

      action def bump
        self.count = count + 1
      end
    end
  end
end
