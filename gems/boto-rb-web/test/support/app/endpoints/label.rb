# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: a page whose template reads the param it was routed with.
    class Label < Boto::PageEndpoint
      get "/labels/:id"
      param :id, Integer
    end
  end
end
