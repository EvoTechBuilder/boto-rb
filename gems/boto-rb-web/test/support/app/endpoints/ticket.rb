# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: authorize refuses the ids of 10 and above; the params are the signed ones in actions.
    class Ticket < Boto::PageEndpoint
      get "/tickets/:id"
      param :id, Integer

      authorize { |_principal, id:| id < 10 }

      action def touch
      end
    end
  end
end
