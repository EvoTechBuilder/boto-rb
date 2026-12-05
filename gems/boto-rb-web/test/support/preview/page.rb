# frozen_string_literal: true

require_relative "tag"

# Fixture: a project's page with a state and a child component.
module PreviewProject
  module Views
    class Page < Boto::PageEndpoint
      get "/preview"

      state :count, Integer, default: 0

      action def bump
        self.count = count + 1
      end
    end
  end
end
