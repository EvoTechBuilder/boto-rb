# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: the action sets the currency cookie to the choice.
    class Currency < Boto::View
      state :code, String, default: "BRL"

      def mount(value)
        self.code = value[:code]
      end

      arg :choice, String
      action def choose(choice:)
        self.code = choice
        set_cookie "currency", choice
      end
    end
  end
end
