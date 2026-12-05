# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: a page in the admin layout, with its own title.
    class AdminPanel < Boto::PageEndpoint
      get "/admin"
      layout :admin

      def title = "Painel"
    end
  end
end
