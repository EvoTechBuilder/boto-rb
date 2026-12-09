# frozen_string_literal: true

module Shop
  module Tally
    # The page has a hook on its counter: the hook sees the mount and each update of the view.
    class Index < Boto::Endpoint
      get "/tally"
      returns EmptySchema

      def call = {}
    end
  end
end
