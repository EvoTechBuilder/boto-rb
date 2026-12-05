# frozen_string_literal: true

module Boto
  module Web
    class AppTest < Minitest::Test
      module WebConflictProject
        module Views
          # Fixture: a page on the route that WebConflictProject::Api::Ticket already answers.
          class Ticket < Boto::PageEndpoint
            get "/tickets/:id"
            param :id, Integer
          end
        end
      end
    end
  end
end
