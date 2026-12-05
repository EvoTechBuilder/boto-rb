# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: the mount reads the currency cookie and sets it back; the action sets it to the choice and, with the
    # sessions plugin, keeps the choice in the session.
    class Currency < Boto::PageEndpoint
      get "/currency"

      state :code, String, default: "BRL"

      arg :choice, String
      action def choose(choice:)
        self.code = choice
        set_cookie "currency", choice
        request.session["seen"] = choice if request.session
      end

      def mount
        self.code = request.cookies.fetch("currency", "BRL")
        set_cookie "currency", code
      end
    end
  end
end
