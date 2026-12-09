# frozen_string_literal: true

module Boto
  module Web
    class AppTest < Minitest::Test
      module WebConflictProject
        # Fixture: an endpoint on the route that WebConflictProject::Api::Ticket already answers.
        class Ticket < Boto::Endpoint
          get "/tickets/:id"
          param :id, Integer

          def call(id:) = { id: }
        end

        module Views
          # Fixture: the view of that endpoint.
          class Ticket < Boto::View
          end
        end
      end
    end
  end
end
