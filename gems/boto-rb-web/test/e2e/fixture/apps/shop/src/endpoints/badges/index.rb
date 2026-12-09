# frozen_string_literal: true

module Shop
  module Badges
    # The view's label is an input of the child badge: a change in the view re-renders the child.
    class Index < Boto::Endpoint
      get "/badges"
      returns EmptySchema

      def call = {}
    end
  end
end
