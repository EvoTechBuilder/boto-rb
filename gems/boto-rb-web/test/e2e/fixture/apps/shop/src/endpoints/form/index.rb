# frozen_string_literal: true

module Shop
  module Form
    # The fields are states of the browser; the debounced save only sends back the time it was saved.
    class Index < Boto::Endpoint
      get "/form"
      returns EmptySchema

      def call = {}
    end
  end
end
