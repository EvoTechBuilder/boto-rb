# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: a view without any layout.
    class Bare < Boto::View
      layout false
    end
  end
end
