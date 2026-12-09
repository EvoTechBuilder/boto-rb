# frozen_string_literal: true

module Shop
  module Modal
    # The modal and its tabs are states of the view: no request leaves the page for them.
    class Index < Boto::Endpoint
      get "/modal"
      returns EmptySchema

      def call = {}
    end
  end
end
