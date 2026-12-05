# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: a page without any layout.
    class Bare < Boto::View
      get "/bare"
      layout false
    end
  end
end
