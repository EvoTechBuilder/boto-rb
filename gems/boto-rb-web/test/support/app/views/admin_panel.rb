# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: a view in the admin layout, with its own title.
    class AdminPanel < Boto::View
      layout :admin

      def title = "Painel"
    end
  end
end
