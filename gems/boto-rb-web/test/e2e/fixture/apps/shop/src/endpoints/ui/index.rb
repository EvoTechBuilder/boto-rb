# frozen_string_literal: true

module Shop
  module Ui
    # The page of the official kit (boto-rb-ui): its dialog, its classes and a form with them.
    class Index < Boto::Endpoint
      get "/ui"
      returns EmptySchema

      def call = {}
    end
  end
end
