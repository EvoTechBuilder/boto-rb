# frozen_string_literal: true

module Shop
  module Testkit
    # The page of the test kit: a card with an action in its content, a model input, and a hook.
    class Index < Boto::Endpoint
      get "/testkit"
      returns EmptySchema

      def call = {}
    end
  end
end
