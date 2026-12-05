# frozen_string_literal: true

module WebAppProject
  module Views
    # Fixture: subscribes to the orders channel of its id, so its live stream follows that channel only.
    class Live < Boto::PageEndpoint
      get "/live/:id"
      param :id, Integer

      subscribe { ["orders:#{id}"] }
    end
  end
end
