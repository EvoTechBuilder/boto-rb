# frozen_string_literal: true

module Shop
  module Dishes
    # The page of the dish form; the form sends its fields to Dishes::Create.
    class New < Boto::Endpoint
      get "/dishes/new"
      returns EmptySchema

      def call = {}
    end
  end
end
