# frozen_string_literal: true

module Shop
  module Dishes
    # The page of the dish form drawn with components (as:); the form sends its fields to Dishes::Create too.
    class Kit < Boto::Endpoint
      get "/dishes/kit/new"
      returns EmptySchema

      def call = {}
    end
  end
end
