# frozen_string_literal: true

module WebAppProject
  module Components
    # Fixture: a child component, reachable only as a browser module (never a route).
    class Badge < Boto::Component
      selector "web-app-badge"
      state :label, String, default: "new"
    end
  end
end
