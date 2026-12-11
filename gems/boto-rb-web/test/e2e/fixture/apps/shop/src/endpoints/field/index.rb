# frozen_string_literal: true

module Shop
  module Field
    # The page holds a field whose model is the page's name.
    class Index < Boto::Endpoint
      get "/field"
      returns EmptySchema

      def call = {}
    end
  end
end
